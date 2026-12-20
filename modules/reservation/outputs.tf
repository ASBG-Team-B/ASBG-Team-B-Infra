############################################
# [예매 처리] 다른 곳(ECS 태스크 정의, 스케일링·로그 파트)에 넘겨줄 값
############################################

# ---------- 재고 (맹영아) ----------

output "dynamodb_table_names" {
  description = "테이블 이름 (앱 환경 변수 TICKETING_TABLES_* 값)"
  value       = local.table_names
}

output "dynamodb_table_arns" {
  value = {
    reservations       = aws_dynamodb_table.reservations.arn
    ticket_stock       = aws_dynamodb_table.ticket_stock.arn
    stock_deductions   = aws_dynamodb_table.stock_deductions.arn
    stock_restore_logs = aws_dynamodb_table.stock_restore_logs.arn
  }
}

output "stock_dynamodb_policy_arn" {
  description = "ECS 태스크 역할(Task Role)에 붙일 DynamoDB 권한 정책"
  value       = aws_iam_policy.stock_dynamodb.arn
}

output "redis_sg_id" {
  value = aws_security_group.redis.id
}

output "redis_host" {
  description = "앱 REDIS_HOST 값. 내부 레코드가 있으면 redis.ticket.internal, 없으면 노드 주소, Redis를 껐으면 null"
  value = !var.enable_redis ? null : (
    var.create_redis_dns_record
    ? "${var.redis_record_name}.${var.internal_domain}"
    : aws_elasticache_cluster.redis[0].cache_nodes[0].address
  )
}

output "redis_port" {
  value = local.redis_port
}

output "stock_container_environment" {
  description = "Stock-related env vars for ECS container definitions (API and worker common)"
  value       = local.stock_container_env
}

# ---------- Application Auto Scaling ----------

output "api_service_name" {
  description = "ALB 요청 수에 따라 확장할 ECS API 서비스 이름"
  value       = aws_ecs_service.api.name
}

output "worker_service_name" {
  description = "예매 큐 적체량에 따라 확장할 ECS Worker 서비스 이름"
  value       = aws_ecs_service.worker.name
}

output "sqs_queue_name" {
  description = "Worker의 대기 메시지 수를 조회할 SQS 예매 큐 이름"
  value       = aws_sqs_queue.reservation.name
}
# ---------- ECS 로그 그룹 (로그/분석 파트 CloudWatch 구독 대상) ----------
output "api_log_group_name" {
  description = "ECS API 로그 그룹 이름 (로그 파트 구독 대상)"
  value       = aws_cloudwatch_log_group.api.name
}

output "worker_log_group_name" {
  description = "ECS 워커 로그 그룹 이름 (로그 파트 구독 대상)"
  value       = aws_cloudwatch_log_group.worker.name
}
