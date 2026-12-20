# terraform output 으로 팀에 공유할 값

output "vpc_id" {
  value = module.network.vpc_id
}

output "private_subnet_ids" {
  value = module.network.private_subnet_ids
}

output "public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "target_group_arn" {
  value = module.entry.target_group_arn
}

output "ecs_api_sg_id" {
  value = module.entry.ecs_api_sg_id
}

output "alb_request_count_resource_label" {
  value = module.entry.alb_request_count_resource_label
}

output "api_url" {
  value = module.entry.api_url
}

output "k6_instance_id" {
  value = module.entry.k6_instance_id
}

output "k6_private_ip" {
  value = module.entry.k6_private_ip
}

output "k6_eip" {
  value = module.entry.k6_eip
}

output "private_zone_id" {
  value = module.entry.private_zone_id
}

# ---------- 예매 처리 · 재고 (맹영아) ----------

output "dynamodb_table_names" {
  value = module.reservation.dynamodb_table_names
}

output "stock_dynamodb_policy_arn" {
  description = "ECS 태스크 역할에 붙일 DynamoDB 권한 정책"
  value       = module.reservation.stock_dynamodb_policy_arn
}

output "redis_host" {
  description = "앱 REDIS_HOST (enable_redis = false면 null)"
  value       = module.reservation.redis_host
}

output "stock_container_environment" {
  description = "ECS 컨테이너 정의 environment에 넣을 재고 쪽 환경 변수"
  value       = module.reservation.stock_container_environment
}

output "sqs_queue_url" {
  description = "Reservation SQS main queue URL"
  value       = module.reservation.sqs_queue_url
}

output "sqs_queue_arn" {
  description = "Reservation SQS main queue ARN"
  value       = module.reservation.sqs_queue_arn
}

output "sqs_dlq_url" {
  description = "Reservation SQS dead-letter queue URL"
  value       = module.reservation.sqs_dlq_url
}

output "sqs_dlq_arn" {
  description = "Reservation SQS dead-letter queue ARN"
  value       = module.reservation.sqs_dlq_arn
}

output "sqs_api_policy_arn" {
  description = "IAM policy ARN for API task SQS send access"
  value       = module.reservation.sqs_api_policy_arn
}

output "sqs_worker_policy_arn" {
  description = "IAM policy ARN for worker task SQS consume/DLQ access"
  value       = module.reservation.sqs_worker_policy_arn
}

output "scaling" {
  description = "Application Auto Scaling 설정 요약. 비활성화 시 enabled=false이며 실시간 지표는 포함하지 않습니다."
  value = {
    enabled  = length(module.scaling) > 0
    services = one(module.scaling[*].services)
    schedule = one(module.scaling[*].schedule)
  }

  precondition {
    condition     = var.scaling_capacity != null || (var.ticket_opening == null && var.api_requests_per_target_per_minute == null && var.worker_backlog_per_task == null)
    error_message = "예약 또는 확장 목표값을 사용하려면 scaling_capacity도 설정하세요."
  }
}
