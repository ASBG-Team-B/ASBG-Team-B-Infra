############################################
# Internal ALB + 대상 그룹 + 리스너 + 액세스 로그 버킷
############################################

data "aws_caller_identity" "current" {}
data "aws_elb_service_account" "this" {}

locals {
  create_log_bucket = var.create_alb_log_bucket != null ? var.create_alb_log_bucket : (var.alb_log_bucket_name == null)
  alb_log_bucket    = local.create_log_bucket ? aws_s3_bucket.alb_logs[0].id : var.alb_log_bucket_name
}

# 로그 파트가 버킷을 따로 주지 않으면 여기서 생성
resource "aws_s3_bucket" "alb_logs" {
  count         = local.create_log_bucket ? 1 : 0
  bucket        = "${var.name}-alb-logs-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
  tags          = merge(var.tags, { Name = "${var.name}-alb-logs" })
}

resource "aws_s3_bucket_public_access_block" "alb_logs" {
  count                   = local.create_log_bucket ? 1 : 0
  bucket                  = aws_s3_bucket.alb_logs[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ALB 액세스 로그는 SSE-S3 암호화만 지원 (S3 기본 암호화가 SSE-S3)
resource "aws_s3_bucket_policy" "alb_logs" {
  count  = local.create_log_bucket ? 1 : 0
  bucket = aws_s3_bucket.alb_logs[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowELBLogDelivery"
      Effect    = "Allow"
      Principal = { AWS = data.aws_elb_service_account.this.arn }
      Action    = "s3:PutObject"
      Resource  = "${aws_s3_bucket.alb_logs[0].arn}/${var.alb_log_prefix}/AWSLogs/${data.aws_caller_identity.current.account_id}/*"
    }]
  })
}

resource "aws_lb" "this" {
  name                       = "${var.name}-alb"
  internal                   = true # 인터넷 비노출
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.private_subnet_ids # 2a, 2c
  drop_invalid_header_fields = true
  idle_timeout               = 60

  access_logs {
    enabled = true
    bucket  = local.alb_log_bucket
    prefix  = var.alb_log_prefix
  }

  tags = merge(var.tags, { Name = "${var.name}-alb" })

  depends_on = [aws_s3_bucket_policy.alb_logs]
}

# 대상 그룹: Fargate(awsvpc)는 IP 타입만 가능
resource "aws_lb_target_group" "api" {
  name                          = "${var.name}-api-tg"
  target_type                   = "ip"
  protocol                      = "HTTP"
  port                          = var.app_port
  vpc_id                        = var.vpc_id
  deregistration_delay          = 30 # 기본 300초 → 짧은 API라 30초면 충분, 축소가 빨라짐
  load_balancing_algorithm_type = "least_outstanding_requests"

  health_check {
    path                = var.health_check_path
    matcher             = "200"
    interval            = 10 # 기본 30초 → 비정상 Task를 더 빨리 제외
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  tags = merge(var.tags, { Name = "${var.name}-api-tg" })
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  # 규칙에 안 맞는 경로는 404
  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "application/json"
      message_body = "{\"message\":\"not found\"}"
      status_code  = "404"
    }
  }
}

resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  condition {
    path_pattern {
      values = concat(var.api_path_patterns, [var.health_check_path])
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}
