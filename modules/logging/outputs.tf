# 다른 파트와 공유할 출력값

output "log_bucket_name" {
  description = "로그 레이크 S3 버킷 이름 → 진입/보안(entry) 모듈의 alb_log_bucket_name 에 입력"
  value       = aws_s3_bucket.lake.bucket
}

output "log_bucket_arn" {
  value = aws_s3_bucket.lake.arn
}

output "waf_log_destination_arn" {
  description = "WAF 로그 Firehose ARN → 진입/보안(entry) 모듈의 waf_log_destination_arn 에 입력"
  value       = aws_kinesis_firehose_delivery_stream.waf.arn
}

output "app_metrics_firehose_name" {
  description = "앱 지표 Firehose 이름 (CloudWatch 구독 대상)"
  value       = aws_kinesis_firehose_delivery_stream.app.name
}

output "glue_database_name" {
  value = aws_glue_catalog_database.logs.name
}

output "athena_workgroup_name" {
  value = aws_athena_workgroup.this.name
}
