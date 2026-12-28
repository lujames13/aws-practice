output "experiment" {
  description = "Values used by experiment/run.sh"
  value = {
    api_url     = aws_apigatewayv2_api.ingest.api_endpoint
    bucket      = aws_s3_bucket.results.id
    instance_id = aws_instance.loadgen.id
    queue_url   = aws_sqs_queue.ingest.url
    dlq_url     = aws_sqs_queue.dlq.url
  }
}
