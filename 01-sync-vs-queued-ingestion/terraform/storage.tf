locals {
  paths = toset(["direct", "queued"])
}

# Identical tables, so the two paths never compete for write capacity.
resource "aws_dynamodb_table" "items" {
  for_each       = local.paths
  name           = "${var.lab}-${each.key}"
  billing_mode   = "PROVISIONED"
  read_capacity  = 25
  write_capacity = var.write_capacity
  hash_key       = "id"

  attribute {
    name = "id"
    type = "S"
  }
}

resource "aws_sqs_queue" "dlq" {
  name                      = "${var.lab}-dlq"
  message_retention_seconds = 1209600
}

resource "aws_sqs_queue" "ingest" {
  name                       = "${var.lab}-ingest"
  visibility_timeout_seconds = 60 # 6x the consumer timeout
  message_retention_seconds  = 86400

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 5
  })
}
