############################################
# 다른 파트에 넘겨줄 값
############################################

# → 예매 처리 파트 (ECS 서비스)
output "target_group_arn" {
  description = "ECS 서비스 load_balancer 블록에 넣을 대상 그룹 ARN"
  value       = aws_lb_target_group.api.arn
}

output "ecs_api_sg_id" {
  description = "예매 API ECS 서비스에 붙일 보안그룹 ID (ALB에서만 인바운드 허용)"
  value       = aws_security_group.ecs.id
}

output "alb_sg_id" {
  value = aws_security_group.alb.id
}

output "listener_arn" {
  description = "ECS 서비스 생성 시 depends_on에 사용"
  value       = aws_lb_listener.http.arn
}

# → 스케일링 파트 (ALBRequestCountPerTarget 지표의 resource_label 재료)
output "alb_arn_suffix" {
  value = aws_lb.this.arn_suffix
}

output "target_group_arn_suffix" {
  value = aws_lb_target_group.api.arn_suffix
}

output "alb_request_count_resource_label" {
  description = "Application Auto Scaling predefined metric ALBRequestCountPerTarget의 resource_label"
  value       = "${aws_lb.this.arn_suffix}/${aws_lb_target_group.api.arn_suffix}"
}

# → 전체 (k6, 테스트)
output "api_url" {
  description = "k6 스크립트에서 쓸 내부 주소"
  value       = "http://${aws_route53_record.api.fqdn}"
}

output "alb_dns_name" {
  value = aws_lb.this.dns_name
}

output "private_zone_id" {
  description = "다른 내부 레코드(예: redis.ticket.internal)를 추가할 때 사용"
  value       = aws_route53_zone.internal.zone_id
}

output "k6_instance_id" {
  description = "aws ssm start-session --target <이 값>"
  value       = aws_instance.k6.id
}

output "k6_private_ip" {
  value = aws_instance.k6.private_ip
}

output "k6_eip" {
  value = aws_eip.k6.public_ip
}

# → 로그/분석 파트
output "web_acl_arn" {
  value = aws_wafv2_web_acl.this.arn
}

output "alb_log_bucket" {
  value = local.alb_log_bucket
}
