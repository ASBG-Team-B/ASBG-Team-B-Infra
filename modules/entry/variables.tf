variable "name" {
  description = "리소스 이름 접두어"
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  description = "k6 EC2를 둘 Public 서브넷 (첫 번째 사용)"
  type        = list(string)
}

variable "private_subnet_ids" {
  description = "Internal ALB를 둘 Private 서브넷 (2개 AZ 이상)"
  type        = list(string)
}

variable "app_port" {
  description = "예매 API 컨테이너 포트 (예매 처리 파트와 맞출 값)"
  type        = number
  default     = 8080
}

variable "health_check_path" {
  description = "ALB 헬스체크 경로 (예매 API가 200을 돌려줘야 함)"
  type        = string
  default     = "/health"
}

variable "api_path_patterns" {
  description = "대상 그룹으로 보낼 경로 (헬스체크 경로 포함 최대 5개)"
  type        = list(string)
  default     = ["/api/*"]
}

variable "internal_domain" {
  description = "Private Hosted Zone 도메인"
  type        = string
  default     = "ticket.internal"
}

variable "api_record_name" {
  description = "API 레코드 이름 → api.ticket.internal"
  type        = string
  default     = "api"
}

variable "alb_log_bucket_name" {
  description = "ALB 액세스 로그 버킷 (로그 파트 버킷). null이면 이 모듈에서 생성"
  type        = string
  default     = null
}

variable "alb_log_prefix" {
  type    = string
  default = "alb"
}

variable "extra_alb_client_sg_ids" {
  description = "k6 외에 ALB에 접근을 허용할 보안그룹"
  type        = list(string)
  default     = []
}

variable "k6_instance_type" {
  description = "k6 EC2 사양 (CPU를 많이 쓰므로 컴퓨팅 최적화)"
  type        = string
  default     = "c6i.large"
}

variable "rate_limit" {
  description = "IP당 허용 요청 수 (evaluation window 동안). 최소 10"
  type        = number
  default     = 300
}

variable "rate_window_sec" {
  description = "요청 수 집계 구간(초): 60, 120, 300, 600 중 하나"
  type        = number
  default     = 60
}

variable "waf_exempt_k6" {
  description = "true면 k6 사설 IP를 요청 수 제한에서 제외. 차단 테스트할 때 false"
  type        = bool
  default     = true
}

variable "waf_extra_exempt_cidrs" {
  description = "추가 예외 CIDR"
  type        = list(string)
  default     = []
}

variable "waf_log_destination_arn" {
  description = "WAF 로그 대상(로그 파트 Firehose ARN, 이름이 aws-waf-logs- 로 시작). null이면 CloudWatch Logs"
  type        = string
  default     = null
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "create_alb_log_bucket" {
  description = "ALB 액세스 로그 버킷을 이 모듈에서 생성할지 여부. true=임시 버킷 생성, false=외부(alb_log_bucket_name) 사용. 로그 파트 연동 시 false"
  type        = bool
  default     = true
}

variable "create_waf_cw_log_group" {
  description = "WAF 로그를 CloudWatch Logs 그룹으로 보낼지 여부. true=이 모듈이 CW 로그그룹 생성, false=외부 Firehose(waf_log_destination_arn)로 전송. 로그 파트 연동 시 false"
  type        = bool
  default     = true
}