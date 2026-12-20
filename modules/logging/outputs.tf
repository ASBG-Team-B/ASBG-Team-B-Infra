############################################
# 다른 파트와 공유할 출력값
############################################

output "log_bucket_name" {
  description = "로그 레이크 S3 버킷 이름 → 진입/보안(entry) 모듈의 alb_log_bucket_name 에 입력"
  value       = aws_s3_bucket.lake.bucket
  # 버킷 정책(ELB 쓰기 허용)이 생긴 뒤에 이 값을 쓰도록 강제.
  # 안 그러면 entry 의 ALB(액세스 로그 켜짐)가 정책보다 먼저 생성돼 첫 apply 가 Access Denied 로 실패할 수 있음.
  depends_on = [aws_s3_bucket_policy.lake]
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

output "app_metrics_firehose_arn" {
  description = "앱 지표 Firehose ARN (루트 구독 destination_arn)"
  value       = aws_kinesis_firehose_delivery_stream.app.arn
}

output "cwlogs_to_firehose_role_arn" {
  description = "CloudWatch Logs → 앱 Firehose 구독 필터 role_arn"
  value       = aws_iam_role.cwlogs_to_firehose.arn
}

output "metric_filter_pattern" {
  description = "앱 지표 구독 필터 패턴 (루트 구독에서 재사용)"
  value       = var.metric_filter_pattern
}