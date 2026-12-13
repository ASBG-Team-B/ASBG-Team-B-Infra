############################################
# Route 53 Private Hosted Zone: VPC 안에서만 조회되는 내부 도메인
# api.<internal_domain> → Internal ALB (ALB를 다시 만들어도 k6 스크립트는 그대로)
############################################

resource "aws_route53_zone" "internal" {
  name    = var.internal_domain
  comment = "${var.name} internal zone"

  vpc {
    vpc_id = var.vpc_id
  }

  tags = merge(var.tags, { Name = "${var.name}-phz" })
}

resource "aws_route53_record" "api" {
  zone_id = aws_route53_zone.internal.zone_id
  name    = "${var.api_record_name}.${var.internal_domain}"
  type    = "A"

  alias {
    name                   = aws_lb.this.dns_name
    zone_id                = aws_lb.this.zone_id
    evaluate_target_health = true
  }
}
