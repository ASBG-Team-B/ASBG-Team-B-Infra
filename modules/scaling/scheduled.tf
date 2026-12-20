# 한 번의 티켓 오픈에 대해 두 서비스의 최소 용량만 변경한다.
locals {
  opening = var.ticket_opening
  scheduled_services = local.opening == null ? {} : {
    api = {
      target   = aws_appautoscaling_target.api
      name     = var.api_service_name
      warm_min = local.opening.api_min
    }
    worker = {
      target   = aws_appautoscaling_target.worker
      name     = var.worker_service_name
      warm_min = local.opening.worker_min
    }
  }

  # timeadd는 입력의 +09:00 오프셋을 유지한다. at 표현식의 시간대는 별도로 지정한다.
  warm_at    = local.opening == null ? null : formatdate("YYYY-MM-DD'T'hh:mm:ss", timeadd(local.opening.opens_at, "-${local.opening.lead_minutes}m"))
  restore_at = local.opening == null ? null : formatdate("YYYY-MM-DD'T'hh:mm:ss", timeadd(local.opening.opens_at, "${local.opening.restore_after_minutes}m"))
}

resource "aws_appautoscaling_scheduled_action" "warm" {
  for_each = local.scheduled_services

  name               = "${each.value.name}-ticket-warm"
  service_namespace  = each.value.target.service_namespace
  resource_id        = each.value.target.resource_id
  scalable_dimension = each.value.target.scalable_dimension
  timezone           = "Asia/Seoul"
  schedule           = "at(${local.warm_at})"

  scalable_target_action {
    min_capacity = each.value.warm_min
  }

  lifecycle {
    precondition {
      condition     = each.value.warm_min >= var.capacity[each.key].min && each.value.warm_min <= var.capacity[each.key].max
      error_message = "${each.key} 사전 확장 수는 해당 서비스의 평상시 최소~최대 범위 안에 있어야 합니다."
    }
  }
}

resource "aws_appautoscaling_scheduled_action" "restore" {
  for_each = local.scheduled_services

  name               = "${each.value.name}-ticket-restore"
  service_namespace  = each.value.target.service_namespace
  resource_id        = each.value.target.resource_id
  scalable_dimension = each.value.target.scalable_dimension
  timezone           = "Asia/Seoul"
  schedule           = "at(${local.restore_at})"

  # 실제 태스크 축소 시점은 Target Tracking이 결정한다.
  scalable_target_action {
    min_capacity = var.capacity[each.key].min
  }
}
