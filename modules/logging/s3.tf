# S3 로그 레이크 (ALB / WAF / 앱 지표 공용)

resource "aws_s3_bucket" "lake" {
  bucket        = local.bucket_name
  force_destroy = true # 테스트 종료 후 destroy 가능하게. 운영 전환 시 false 로
  tags          = merge(var.tags, { Name = "${var.name}-logs" })
}

resource "aws_s3_bucket_public_access_block" "lake" {
  bucket                  = aws_s3_bucket.lake.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ALB 액세스 로그는 SSE-S3(AES256)만 지원하므로 버킷 기본 암호화도 SSE-S3 로
resource "aws_s3_bucket_server_side_encryption_configuration" "lake" {
  bucket = aws_s3_bucket.lake.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# 보관 기간 지나면 자동 삭제 (로그가 무한정 쌓여 비용 늘지 않게)
resource "aws_s3_bucket_lifecycle_configuration" "lake" {
  bucket = aws_s3_bucket.lake.id
  rule {
    id     = "expire-logs"
    status = "Enabled"
    filter {}
    expiration {
      days = var.log_retention_days
    }
  }
}

# ALB 액세스 로그 전송 허용 (entry/alb.tf 의 정책과 같은 내용)
resource "aws_s3_bucket_policy" "lake" {
  bucket = aws_s3_bucket.lake.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowELBLogDelivery"
      Effect    = "Allow"
      Principal = { AWS = data.aws_elb_service_account.this.arn }
      Action    = "s3:PutObject"
      Resource  = "${aws_s3_bucket.lake.arn}/${var.alb_log_prefix}/AWSLogs/${local.account_id}/*"
    }]
  })
}
