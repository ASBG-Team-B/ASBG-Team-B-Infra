############################################
# [예매 처리] 모듈 입력값
# 재고(DynamoDB·ElastiCache) 부분: 맹영아 / ECS·SQS·이벤트 부분은 이어서 추가
############################################

variable "name" {
  description = "리소스 이름 접두어"
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  description = "ElastiCache(및 ECS)를 둘 Private 서브넷 [2a, 2c]"
  type        = list(string)
}

variable "tags" {
  type    = map(string)
  default = {}
}

# ---------- DynamoDB ----------

variable "dynamodb_deletion_protection" {
  description = "true면 테이블 삭제(destroy) 방지. 개발 환경이라 기본 false (테스트 후 destroy 가능)"
  type        = bool
  default     = false
}

# ---------- ElastiCache (Redis) ----------

variable "enable_redis" {
  description = "켜 둔 시간만큼 과금 → 부하 테스트하는 날만 true로 apply. false면 앱은 캐시 없이 DynamoDB만으로 동작"
  type        = bool
  default     = false
}

variable "redis_client_sg_ids" {
  description = "Redis(6379)에 접근할 보안 그룹 (예매 API·워커 ECS 태스크)"
  type        = list(string)
  default     = []
}

variable "redis_node_type" {
  description = "가장 작은 노드로 시작"
  type        = string
  default     = "cache.t4g.micro"
}

variable "redis_engine_version" {
  type    = string
  default = "7.1"
}

variable "redis_parameter_group_name" {
  description = "엔진 버전과 맞는 기본 파라미터 그룹"
  type        = string
  default     = "default.redis7"
}

variable "create_redis_dns_record" {
  description = "Private Hosted Zone에 redis.<internal_domain> 레코드를 만들지"
  type        = bool
  default     = true
}

variable "private_zone_id" {
  description = "진입/보안 파트 출력값 module.entry.private_zone_id"
  type        = string
  default     = null
}

variable "internal_domain" {
  description = "Private Hosted Zone 도메인 (진입/보안 파트와 같은 값)"
  type        = string
  default     = "ticket.internal"
}

variable "redis_record_name" {
  description = "Redis 내부 레코드 이름 → redis.ticket.internal"
  type        = string
  default     = "redis"
}


# ---------- ECS (API / worker) ----------

variable "container_image" {
  description = "Container image URI shared by API and worker"
  type        = string
}

variable "app_port" {
  description = "Container port (same value as entry module app_port)"
  type        = number
}

variable "api_sg_id" {
  description = "API ECS service security group (module.entry.ecs_api_sg_id)"
  type        = string
}

variable "target_group_arn" {
  description = "ALB target group ARN (module.entry.target_group_arn)"
  type        = string
}

variable "api_cpu" {
  type    = string
  default = "1024"
}

variable "api_memory" {
  type    = string
  default = "2048"
}

variable "worker_cpu" {
  type    = string
  default = "512"
}

variable "worker_memory" {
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

variable "enable_container_insights" {
  description = "Worker 확장에 필요한 서비스별 RunningTaskCount 지표 수집"
  type        = bool
  default     = false
}
