############################################
# [예매 처리 · 맹영아] ElastiCache(Redis): 잔여 재고 캐시 + 매진 플래그
#
# - 판매 여부는 항상 DynamoDB가 판단하고 Redis는 "보여주기·빠른 거절"용이라,
#   캐시가 비거나 장애가 나도 예매는 계속됨 → 노드 1개, 복제본 없음
# - 켜 둔 시간만큼 과금 → 기본값은 끔(enable_redis = false). 부하 테스트하는 날만 true로 apply
# - 전송 중 암호화(TLS)는 끔: VPC 안, 보안 그룹으로 ECS에서만 접근
#   (켜려면 앱에 SPRING_DATA_REDIS_SSL_ENABLED=true 추가 필요)
############################################

locals {
  redis_port = 6379
}

# Redis 보안 그룹: 6379는 예매 API·워커 보안 그룹에서만 허용 (요금 없음, 항상 만들어 둠)
resource "aws_security_group" "redis" {
  name        = "${var.name}-redis-sg"
  description = "ElastiCache Redis: 6379 only from reservation ECS tasks"
  vpc_id      = var.vpc_id
  tags        = merge(var.tags, { Name = "${var.name}-redis-sg" })
}

# 보안 그룹 ID는 apply 전에는 알 수 없으므로 for_each 대신 count(목록 길이)로 만듦
resource "aws_vpc_security_group_ingress_rule" "redis_from_clients" {
  count                        = length(var.redis_client_sg_ids)
  security_group_id            = aws_security_group.redis.id
  description                  = "Redis from reservation ECS tasks"
  ip_protocol                  = "tcp"
  from_port                    = local.redis_port
  to_port                      = local.redis_port
  referenced_security_group_id = var.redis_client_sg_ids[count.index]
}

resource "aws_elasticache_subnet_group" "redis" {
  name        = "${var.name}-redis-subnets"
  description = "Private subnets for reservation stock cache"
  subnet_ids  = var.private_subnet_ids
  tags        = var.tags
}

resource "aws_elasticache_cluster" "redis" {
  count = var.enable_redis ? 1 : 0

  cluster_id           = "${var.name}-redis"
  engine               = "redis"
  engine_version       = var.redis_engine_version
  node_type            = var.redis_node_type
  num_cache_nodes      = 1
  port                 = local.redis_port
  parameter_group_name = var.redis_parameter_group_name
  subnet_group_name    = aws_elasticache_subnet_group.redis.name
  security_group_ids   = [aws_security_group.redis.id]

  # 캐시는 언제든 DynamoDB 값으로 다시 채우므로 백업 불필요
  snapshot_retention_limit = 0
  apply_immediately        = true

  tags = merge(var.tags, { Name = "${var.name}-redis" })
}

# redis.ticket.internal → 노드 주소. ElastiCache를 다시 만들어도 앱의 REDIS_HOST는 그대로
resource "aws_route53_record" "redis" {
  count = var.enable_redis && var.create_redis_dns_record ? 1 : 0

  zone_id = var.private_zone_id
  name    = "${var.redis_record_name}.${var.internal_domain}"
  type    = "CNAME"
  ttl     = 60
  records = [aws_elasticache_cluster.redis[0].cache_nodes[0].address]
}
