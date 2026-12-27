# /// script
# requires-python = ">=3.11"
# dependencies = ["boto3[crt]>=1.42"]
# ///
"""Download stored items, DLQ depth and CloudWatch metrics into raw/."""
import argparse
import csv
import json
import os
import time
from datetime import datetime, timedelta, timezone
from pathlib import Path

import boto3

LAB = os.environ.get("TF_VAR_lab", "lab01-ingest")
RAW = Path(__file__).parent / "raw"
parser = argparse.ArgumentParser()
parser.add_argument("--start", required=True)
start = datetime.fromisoformat(parser.parse_args().start.replace("Z", "+00:00"))

dynamodb = boto3.client("dynamodb")
for path in ("direct", "queued"):
    pages = dynamodb.get_paginator("scan").paginate(
        TableName=f"{LAB}-{path}",
        ConsistentRead=True,
        ProjectionExpression="id, sent_at, stored_at",
    )
    with open(RAW / f"items-{path}.csv", "w", newline="") as file:
        writer = csv.writer(file)
        for page in pages:
            for item in page["Items"]:
                writer.writerow([item["id"]["S"], item["sent_at"]["N"], item["stored_at"]["N"]])

time.sleep(60)  # CloudWatch metrics arrive about a minute late
cloudwatch = boto3.client("cloudwatch")
end = datetime.now(timezone.utc) + timedelta(minutes=1)


def metric(namespace, name, stat, **dimensions):
    points = cloudwatch.get_metric_statistics(
        Namespace=namespace,
        MetricName=name,
        Dimensions=[{"Name": k, "Value": v} for k, v in dimensions.items()],
        StartTime=start,
        EndTime=end,
        Period=300,
        Statistics=[stat],
    )["Datapoints"]
    values = [p[stat] for p in points]
    return (sum(values) if stat == "Sum" else max(values)) if values else 0


sqs = boto3.client("sqs")
dlq = sqs.get_queue_url(QueueName=f"{LAB}-dlq")["QueueUrl"]
attributes = sqs.get_queue_attributes(QueueUrl=dlq, AttributeNames=["ApproximateNumberOfMessages"])
limits = {
    "account_lambda_concurrency_limit": boto3.client("lambda").get_account_settings()[
        "AccountLimit"
    ]["ConcurrentExecutions"],
    "dlq_messages": int(attributes["Attributes"]["ApproximateNumberOfMessages"]),
}
for path in ("direct", "queued"):
    limits[path] = {
        "lambda_throttles": metric("AWS/Lambda", "Throttles", "Sum", FunctionName=f"{LAB}-{path}"),
        "lambda_errors": metric("AWS/Lambda", "Errors", "Sum", FunctionName=f"{LAB}-{path}"),
        "lambda_max_concurrency": metric(
            "AWS/Lambda", "ConcurrentExecutions", "Maximum", FunctionName=f"{LAB}-{path}"
        ),
        "dynamodb_write_throttle_events": metric(
            "AWS/DynamoDB", "WriteThrottleEvents", "Sum", TableName=f"{LAB}-{path}"
        ),
    }
(RAW / "limits.json").write_text(json.dumps(limits, indent=2))
