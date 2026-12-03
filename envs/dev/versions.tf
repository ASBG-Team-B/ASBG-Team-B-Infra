terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.60, < 7.0"
    }
  }

  # 팀원 모두가 같은 상태 파일을 쓰도록 S3 백엔드 사용 (버킷은 한 명이 먼저 만들어 공유)
  # 처음엔 주석 처리한 채 로컬로 테스트하고, 합칠 때 주석 해제 → terraform init -migrate-state
  # backend "s3" {
  #   bucket       = "team2-ticket-tfstate-<계정ID>"
  #   key          = "dev/terraform.tfstate"
  #   region       = "ap-northeast-2"
  #   use_lockfile = true # 동시에 apply 하는 것을 막음 (Terraform 1.10+)
  # }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project = "asbg-final-team2"
      Env     = "dev"
      Managed = "terraform"
    }
  }
}
