data "aws_iam_policy_document" "lambda_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "archive_file" "lambda" {
  for_each    = { direct = "direct.py", queued = "consumer.py" }
  type        = "zip"
  source_file = "${path.module}/../lambda/${each.value}"
  output_path = "${path.module}/../build/${each.key}.zip"
}

resource "aws_cloudwatch_log_group" "lambda" {
  for_each          = local.paths
  name              = "/aws/lambda/${var.lab}-${each.key}"
  retention_in_days = 1
}

resource "aws_iam_role" "lambda" {
  for_each           = local.paths
  name               = "${var.lab}-${each.key}-lambda"
  assume_role_policy = data.aws_iam_policy_document.lambda_trust.json
}

data "aws_iam_policy_document" "lambda" {
  for_each = local.paths

  statement {
    actions   = ["dynamodb:PutItem"]
    resources = [aws_dynamodb_table.items[each.key].arn]
  }
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.lambda[each.key].arn}:*"]
  }
  dynamic "statement" {
    for_each = each.key == "queued" ? [1] : []
    content {
      actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
      resources = [aws_sqs_queue.ingest.arn]
    }
  }
}

resource "aws_iam_role_policy" "lambda" {
  for_each = local.paths
  name     = "access"
  role     = aws_iam_role.lambda[each.key].id
  policy   = data.aws_iam_policy_document.lambda[each.key].json
}

resource "aws_lambda_function" "direct" {
  function_name    = "${var.lab}-direct"
  role             = aws_iam_role.lambda["direct"].arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "direct.handler"
  filename         = data.archive_file.lambda["direct"].output_path
  source_code_hash = data.archive_file.lambda["direct"].output_base64sha256
  memory_size      = 512
  timeout          = 10

  environment {
    variables = { TABLE = aws_dynamodb_table.items["direct"].name }
  }
  depends_on = [aws_iam_role_policy.lambda, aws_cloudwatch_log_group.lambda]
}

resource "aws_lambda_function" "consumer" {
  function_name    = "${var.lab}-queued"
  role             = aws_iam_role.lambda["queued"].arn
  runtime          = "python3.13"
  architectures    = ["arm64"]
  handler          = "consumer.handler"
  filename         = data.archive_file.lambda["queued"].output_path
  source_code_hash = data.archive_file.lambda["queued"].output_base64sha256
  memory_size      = 512
  timeout          = 10

  environment {
    variables = {
      TABLE             = aws_dynamodb_table.items["queued"].name
      WRITES_PER_SECOND = var.consumer_writes_per_second
    }
  }
  depends_on = [aws_iam_role_policy.lambda, aws_cloudwatch_log_group.lambda]

  lifecycle {
    precondition {
      condition     = var.consumer_concurrency * var.consumer_writes_per_second <= var.write_capacity
      error_message = "Consumers must not write faster than the table's write capacity."
    }
  }
}

resource "aws_lambda_event_source_mapping" "consumer" {
  event_source_arn        = aws_sqs_queue.ingest.arn
  function_name           = aws_lambda_function.consumer.arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"]

  scaling_config {
    maximum_concurrency = var.consumer_concurrency
  }
}
