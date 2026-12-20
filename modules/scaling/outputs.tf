output "services" {
  description = "서비스별 확장 대상, 평상시 용량 범위, 정책 및 목표값. 실시간 실행 개수는 ECS에서 확인합니다."
  value = {
    api = {
      resource_id                    = aws_appautoscaling_target.api.resource_id
      baseline                       = var.capacity.api
      policy_name                    = aws_appautoscaling_policy.api.name
      policy_arn                     = aws_appautoscaling_policy.api.arn
      requests_per_target_per_minute = var.api_requests_per_target_per_minute
    }
    worker = {
      resource_id      = aws_appautoscaling_target.worker.resource_id
      baseline         = var.capacity.worker
      policy_name      = aws_appautoscaling_policy.worker.name
      policy_arn       = aws_appautoscaling_policy.worker.arn
      queue_name       = var.sqs_queue_name
      backlog_per_task = var.worker_backlog_per_task
    }
  }
}

output "schedule" {
  description = "서비스별 일회성 예약과 복원 최소값. 예약이 없으면 빈 맵입니다."
  value = {
    for key, action in aws_appautoscaling_scheduled_action.warm : key => {
      timezone     = action.timezone
      warm_name    = action.name
      warm_at      = action.schedule
      warm_min     = local.scheduled_services[key].warm_min
      restore_name = aws_appautoscaling_scheduled_action.restore[key].name
      restore_at   = aws_appautoscaling_scheduled_action.restore[key].schedule
      restore_min  = var.capacity[key].min
    }
  }
}
