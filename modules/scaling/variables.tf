variable "ecs_cluster_name" {
  description = "API와 Worker가 속한 ECS 클러스터 이름"
  type        = string
  nullable    = false
}

variable "api_service_name" {
  description = "ECS API 서비스 이름"
  type        = string
  nullable    = false
}

variable "worker_service_name" {
  description = "ECS Worker 서비스 이름"
  type        = string
  nullable    = false
}

variable "capacity" {
  description = "서비스별 최소 및 최대 태스크 수"
  type = object({
    api    = object({ min = number, max = number })
    worker = object({ min = number, max = number })
  })
  nullable = false

  validation {
    condition = try(alltrue([
      for limits in [var.capacity.api, var.capacity.worker] :
      limits.min >= 1 && limits.min <= limits.max &&
      floor(limits.min) == limits.min && floor(limits.max) == limits.max
    ]), false)
    error_message = "API와 Worker 각각 1 이상인 정수로 min과 max를 지정하세요. min은 max 이하여야 합니다."
  }
}

variable "alb_request_count_resource_label" {
  description = "API ALB와 대상 그룹의 ARN 접미사를 /로 연결한 값"
  type        = string
  nullable    = false
}

variable "api_requests_per_target_per_minute" {
  description = "API 정상 대상 하나당 1분 동안의 목표 HTTP 요청 수"
  type        = number
  nullable    = false

  validation {
    condition     = var.api_requests_per_target_per_minute > 0
    error_message = "API 대상당 분당 목표 요청 수는 0보다 커야 합니다."
  }
}

variable "sqs_queue_name" {
  description = "Worker가 소비하는 예매 메인 큐 이름"
  type        = string
  nullable    = false
}

variable "worker_backlog_per_task" {
  description = "실행 중인 Worker 태스크 하나당 목표 대기 메시지 수"
  type        = number
  nullable    = false

  validation {
    condition     = var.worker_backlog_per_task > 0
    error_message = "Worker당 목표 대기 메시지 수는 0보다 커야 합니다."
  }
}

variable "ticket_opening" {
  description = "단일 티켓 오픈 일정. 한국 시각(예: 2030-01-01T20:00:00+09:00) 기준이며 null이면 예약하지 않습니다."
  type = object({
    opens_at              = string
    api_min               = number
    worker_min            = number
    lead_minutes          = optional(number, 5)
    restore_after_minutes = optional(number, 15)
  })
  default = null

  validation {
    condition = var.ticket_opening == null ? true : try(
      endswith(var.ticket_opening.opens_at, "+09:00") &&
      can(timeadd(var.ticket_opening.opens_at, "0m")) &&
      alltrue([for n in [
        var.ticket_opening.api_min, var.ticket_opening.worker_min,
        var.ticket_opening.lead_minutes, var.ticket_opening.restore_after_minutes
      ] : n > 0 && floor(n) == n]), false
    )
    error_message = "opens_at은 +09:00 한국 시각으로, 태스크 수와 분 단위 시간은 양의 정수로 입력하세요."
  }
}
