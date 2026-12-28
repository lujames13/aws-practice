resource "aws_apigatewayv2_api" "ingest" {
  name          = "${var.lab}-api"
  protocol_type = "HTTP"
}

# The API has no authentication, so a hard rate cap limits abuse and cost.
resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.ingest.id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    throttling_rate_limit  = 500
    throttling_burst_limit = 500
  }
}

resource "aws_apigatewayv2_integration" "direct" {
  api_id                 = aws_apigatewayv2_api.ingest.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.direct.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_lambda_permission" "api" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.direct.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.ingest.execution_arn}/*/*/direct"
}

data "aws_iam_policy_document" "api_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["apigateway.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "api" {
  name               = "${var.lab}-api"
  assume_role_policy = data.aws_iam_policy_document.api_trust.json
}

data "aws_iam_policy_document" "api" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.ingest.arn]
  }
}

resource "aws_iam_role_policy" "api" {
  name   = "send-message"
  role   = aws_iam_role.api.id
  policy = data.aws_iam_policy_document.api.json
}

# API Gateway calls SQS itself: no Lambda on the accept path.
resource "aws_apigatewayv2_integration" "queued" {
  api_id                 = aws_apigatewayv2_api.ingest.id
  integration_type       = "AWS_PROXY"
  integration_subtype    = "SQS-SendMessage"
  credentials_arn        = aws_iam_role.api.arn
  payload_format_version = "1.0"

  request_parameters = {
    QueueUrl    = aws_sqs_queue.ingest.url
    MessageBody = "$request.body"
  }
}

resource "aws_apigatewayv2_route" "ingest" {
  for_each = {
    direct = aws_apigatewayv2_integration.direct.id
    queued = aws_apigatewayv2_integration.queued.id
  }
  api_id    = aws_apigatewayv2_api.ingest.id
  route_key = "POST /${each.key}"
  target    = "integrations/${each.value}"
}
