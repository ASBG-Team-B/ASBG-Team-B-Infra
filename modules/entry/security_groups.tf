############################################
# 보안그룹 체인: k6 → ALB → ECS
# IP 대신 보안그룹 ID로 허용 (Fargate Task IP는 뜰 때마다 바뀌기 때문)
############################################

resource "aws_security_group" "k6" {
  name        = "${var.name}-k6-sg"
  description = "k6 load generator: no inbound (SSM only), outbound all"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-k6-sg" })
}

resource "aws_vpc_security_group_egress_rule" "k6_all" {
  security_group_id = aws_security_group.k6.id
  description       = "outbound all (k6 install via EIP, requests to ALB)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_security_group" "alb" {
  name        = "${var.name}-alb-sg"
  description = "Internal ALB: HTTP only from k6 SG"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-alb-sg" })
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_k6" {
  security_group_id            = aws_security_group.alb.id
  description                  = "HTTP from k6"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.k6.id
}

# 추가로 ALB에 접근해야 하는 보안그룹(예: 다른 파트의 테스트용 리소스)
resource "aws_vpc_security_group_ingress_rule" "alb_from_extra" {
  for_each                     = toset(var.extra_alb_client_sg_ids)
  security_group_id            = aws_security_group.alb.id
  description                  = "HTTP from extra client SG"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = each.value
}

resource "aws_vpc_security_group_egress_rule" "alb_to_ecs" {
  security_group_id            = aws_security_group.alb.id
  description                  = "to ECS tasks (app port)"
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
  referenced_security_group_id = aws_security_group.ecs.id
}

# ECS 예매 API Task용 보안그룹: 예매 처리 파트가 ECS 서비스에 이 ID를 사용
resource "aws_security_group" "ecs" {
  name        = "${var.name}-ecs-api-sg"
  description = "ECS reservation API: app port only from ALB SG"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-ecs-api-sg" })
}

resource "aws_vpc_security_group_ingress_rule" "ecs_from_alb" {
  security_group_id            = aws_security_group.ecs.id
  description                  = "app port from ALB"
  ip_protocol                  = "tcp"
  from_port                    = var.app_port
  to_port                      = var.app_port
  referenced_security_group_id = aws_security_group.alb.id
}

resource "aws_vpc_security_group_egress_rule" "ecs_all" {
  security_group_id = aws_security_group.ecs.id
  description       = "outbound all (SQS, DynamoDB, Redis, ECR via NAT/endpoints)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}
