variable "region" {
  type    = string
  default = "ap-northeast-2"
}

variable "name" {
  description = "리소스 이름 접두어"
  type        = string
  default     = "team2-ticket"
}

variable "enable_nat_gateway" {
  description = "NAT는 켜두는 동안 시간당 요금 발생. 테스트 안 할 땐 false로 apply"
  type        = bool
  default     = true
}

variable "app_port" {
  description = "예매 API 컨테이너 포트 (예매 처리 파트와 합의)"
  type        = number
  default     = 8080
}

variable "waf_rate_limit" {
  description = "IP당 1분 허용 요청 수"
  type        = number
  default     = 300
}

variable "waf_exempt_k6" {
  description = "false로 바꾸고 apply하면 k6도 제한 대상 → 차단 테스트"
  type        = bool
  default     = true
}

variable "enable_redis" {
  description = "ElastiCache는 켜 둔 시간만큼 과금. 부하 테스트하는 날만 true로 apply"
  type        = bool
  default     = false
}

variable "alb_log_bucket_name" {
  type    = string
  default = null
}

variable "waf_log_destination_arn" {
  type    = string
  default = null
}


variable "container_image" {
  description = "ECR image URI for API and worker containers"
  type        = string
}

variable "api_cpu" {
  type    = string
  default = "512"
}

variable "api_memory" {
  type    = string
  default = "1024"
}

variable "api_desired_count" {
  type    = number
  default = 1
}

variable "worker_desired_count" {
  type    = number
  default = 1
}

variable "api_requests_per_target_per_minute" {
  description = "미지정 시 6000. API 대상당 분당 목표 요청 수(초당 요청 수 × 60)"
  type        = number
  default     = null
}

variable "scaling_capacity" {
  description = "기본 최소 수는 서비스별 desired_count를 따릅니다. null이면 자동 확장을 끕니다."
  type = object({
    api    = optional(object({ min = optional(number), max = number }), { max = 5 })
    worker = optional(object({ min = optional(number), max = number }), { max = 10 })
  })
  default = {}
}

variable "forecast_schedule" {
  description = "Optional one-time forecast invocation in Asia/Seoul."
  type = object({
    invoke_at    = string
    event_id     = string
    opens_at     = optional(string)
    past_peaks   = optional(list(number), [])
    scenario_rps = optional(number)
  })
  default = null
}

variable "enable_api_latency_anomaly" {
  description = "Enable the API p95 latency anomaly alarm."
  type        = bool
  default     = false
}


variable "worker_backlog_per_task" {
  description = "미지정 시 50. 실행 중인 Worker 하나당 목표 대기 메시지 수"
  type        = number
  default     = null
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
}
