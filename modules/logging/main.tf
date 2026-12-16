# 공통 데이터 소스 / 로컬 값

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# ap-northeast-2(서울)는 ALB 로그 전송 주체로 ELB 서비스 계정을 씀 (entry/alb.tf 와 동일 방식)
data "aws_elb_service_account" "this" {}

locals {
  account_id  = data.aws_caller_identity.current.account_id
  region      = data.aws_region.current.name
  bucket_name = "${var.name}-logs-${local.account_id}"
}
