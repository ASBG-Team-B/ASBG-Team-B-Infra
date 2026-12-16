# 로그/분석 모듈 입력값

variable "name" {
  description = "모든 리소스 이름 접두어 (ASBG-Team-B-Infra 의 var.name 과 동일하게)"
  type        = string
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "log_retention_days" {
  description = "S3 로그 레이크 보관 일수 (지나면 자동 삭제)"
  type        = number
  default     = 14
}

variable "glue_database_name" {
  description = "Glue 카탈로그 데이터베이스 이름 (athena/*.sql 과 동일하게 유지)"
  type        = string
  default     = "ticketing_logs"
}

variable "app_log_group_names" {
  description = "stock.metrics 가 나오는 ECS 로그 그룹들 (api, worker). 비면 구독 필터를 만들지 않음 (ECS 파트 배포 전에도 apply 가능)"
  type        = list(string)
  default     = []
}

variable "metric_filter_pattern" {
  description = "구독 필터 패턴. JSON 지표 줄만 추려 Firehose 로 보냄 (일반 스프링 로그는 JSON 이 아니라 제외됨)"
  type        = string
  default     = "{ $.metric = \"stock_deduct\" || $.metric = \"stock_restore\" }"
}

variable "firehose_buffer_interval" {
  description = "Firehose 적재 간격(초). 짧을수록 S3 에 빨리 보이지만 작은 파일이 많아짐"
  type        = number
  default     = 60
}

variable "firehose_buffer_size_mb" {
  description = "앱 지표 Firehose 버퍼 크기(MB). Parquet 변환은 최소 64 권장"
  type        = number
  default     = 64
}

variable "athena_bytes_scanned_cutoff" {
  description = "Athena 쿼리당 스캔 상한(byte). 비용 폭주 가드. 기본 1GiB"
  type        = number
  default     = 1073741824
}

variable "alb_log_prefix" {
  description = "ALB 액세스 로그 prefix (entry 모듈의 alb_log_prefix 와 동일하게)"
  type        = string
  default     = "alb"
}
