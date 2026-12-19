############################################
# AWS WAF (Regional, 서울) → Internal ALB에 부착
# Internal ALB라 k6 요청은 사설 IP로 들어옴 → 예외 IP set = k6 사설 IP
############################################

locals {
  # waf_exempt_k6 = false 로 두면 k6도 제한 대상 → 차단 테스트용
  waf_exempt_cidrs = concat(
    var.waf_exempt_k6 ? ["${aws_instance.k6.private_ip}/32"] : [],
    var.waf_extra_exempt_cidrs
  )

  # 플래그가 null이면 기존 동작(ARN 미지정 시에만 CloudWatch 로그그룹 생성)으로 폴백.
  # 플래그를 명시하면 그 값을 따르므로, dev는 false로 두어 plan 시점에 count가 확정된다.
  create_waf_cw_log_group = var.create_waf_cw_log_group != null ? var.create_waf_cw_log_group : (var.waf_log_destination_arn == null)
}

resource "aws_wafv2_ip_set" "exempt" {
  name               = "${var.name}-waf-exempt"
  description        = "Rate limit exemption - k6 private IP"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  addresses          = local.waf_exempt_cidrs
  tags               = var.tags
}

resource "aws_wafv2_web_acl" "this" {
  name        = "${var.name}-web-acl"
  description = "Entry protection for internal ALB"
  scope       = "REGIONAL"

  default_action {
    allow {}
  }

  custom_response_body {
    key          = "too_many_requests"
    content_type = "APPLICATION_JSON"
    content      = "{\"message\":\"too many requests\"}"
  }

  # P1. 흔한 웹 공격 차단 (AWS 관리형)
  rule {
    name     = "aws-common"
    priority = 1

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesCommonRuleSet"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-aws-common"
      sampled_requests_enabled   = true
    }
  }

  # P2. 알려진 악성 입력 차단 (AWS 관리형)
  rule {
    name     = "aws-known-bad-inputs"
    priority = 2

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-aws-bad-inputs"
      sampled_requests_enabled   = true
    }
  }

  # P3. IP당 요청 수 제한 (예외 IP set 제외) → 초과 시 429
  rule {
    name     = "rate-limit-per-ip"
    priority = 3

    action {
      block {
        custom_response {
          response_code            = 429
          custom_response_body_key = "too_many_requests"
        }
      }
    }

    statement {
      rate_based_statement {
        limit                 = var.rate_limit
        evaluation_window_sec = var.rate_window_sec
        aggregate_key_type    = "IP"

        scope_down_statement {
          not_statement {
            statement {
              ip_set_reference_statement {
                arn = aws_wafv2_ip_set.exempt.arn
              }
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-rate-limit"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${var.name}-web-acl"
    sampled_requests_enabled   = true
  }

  tags = var.tags
}

resource "aws_wafv2_web_acl_association" "alb" {
  resource_arn = aws_lb.this.arn
  web_acl_arn  = aws_wafv2_web_acl.this.arn
}

# WAF 로그: 로그 파트의 Firehose ARN을 받으면 그쪽으로, 없으면 CloudWatch Logs로
# (대상 이름은 반드시 aws-waf-logs- 로 시작해야 함)
resource "aws_cloudwatch_log_group" "waf" {
  count             = local.create_waf_cw_log_group ? 1 : 0
  name              = "aws-waf-logs-${var.name}"
  retention_in_days = 7
  tags              = var.tags
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  resource_arn = aws_wafv2_web_acl.this.arn
  log_destination_configs = [
    local.create_waf_cw_log_group ? aws_cloudwatch_log_group.waf[0].arn : var.waf_log_destination_arn
  ]
}
