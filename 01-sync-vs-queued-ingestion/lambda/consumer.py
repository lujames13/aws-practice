"""Queued path: drain SQS no faster than the table can absorb."""
import json
import os
import time

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

INTERVAL = 1 / float(os.environ["WRITES_PER_SECOND"])
table = boto3.resource(
    "dynamodb",
    config=Config(retries={"mode": "standard", "total_max_attempts": 3}),
).Table(os.environ["TABLE"])
next_slot = 0.0  # survives between invocations of the same execution environment


def pace():
    global next_slot
    now = time.monotonic()
    if next_slot > now:
        time.sleep(next_slot - now)
    next_slot = max(next_slot, now) + INTERVAL


def handler(event, _context):
    failures = []
    for record in event["Records"]:
        pace()
        try:
            item = json.loads(record["body"])
            item["stored_at"] = int(time.time() * 1000)
            table.put_item(Item=item, ConditionExpression="attribute_not_exists(id)")
        except ClientError as error:
            # SQS delivers at least once, so a duplicate counts as success.
            if error.response["Error"]["Code"] != "ConditionalCheckFailedException":
                failures.append({"itemIdentifier": record["messageId"]})
        except (ValueError, TypeError):
            failures.append({"itemIdentifier": record["messageId"]})  # ends in the DLQ
    return {"batchItemFailures": failures}
