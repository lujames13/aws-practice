"""Synchronous path: store the item before answering the caller."""
import json
import os
import time

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

THROTTLES = {"ProvisionedThroughputExceededException", "ThrottlingException"}
table = boto3.resource(
    "dynamodb",
    config=Config(retries={"mode": "standard", "total_max_attempts": 3}),
).Table(os.environ["TABLE"])


def handler(event, _context):
    item = json.loads(event["body"])
    item["stored_at"] = int(time.time() * 1000)
    try:
        table.put_item(Item=item, ConditionExpression="attribute_not_exists(id)")
    except ClientError as error:
        code = error.response["Error"]["Code"]
        if code in THROTTLES:
            return {"statusCode": 503, "body": "backend throttled"}
        if code != "ConditionalCheckFailedException":  # a duplicate is already stored
            raise
    return {"statusCode": 200, "body": "stored"}
