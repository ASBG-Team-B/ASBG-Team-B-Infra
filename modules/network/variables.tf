variable "name" {
  description = "리소스 이름 접두어 (예: team2-ticket)"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR"
  type        = string
  default     = "10.0.0.0/16"
}

variable "azs" {
  description = "사용할 AZ 목록 (팀 아키텍처: 2a, 2c)"
  type        = list(string)
  default     = ["ap-northeast-2a", "ap-northeast-2c"]
}

variable "enable_nat_gateway" {
  description = "Private 서브넷의 인터넷 출구(NAT). Fargate가 ECR 이미지 pull, SQS/SNS 호출에 사용"
  type        = bool
  default     = true
}

variable "single_nat_gateway" {
  description = "true면 NAT 1개만 생성(비용 절감), false면 AZ마다 1개"
  type        = bool
  default     = true
}

variable "tags" {
  description = "공통 태그"
  type        = map(string)
  default     = {}
}
