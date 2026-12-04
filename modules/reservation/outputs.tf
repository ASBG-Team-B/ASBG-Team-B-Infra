############################################
# [예매 처리] 다른 곳(ECS 태스크 정의, 스케일링·로그 파트)에 넘겨줄 값
############################################

# ---------- 재고 (맹영아) ----------

output "dynamodb_table_names" {
  description = "테이블 이름 (앱 환경 변수 TICKETING_TABLES_* 값)"
  value       = local.table_names
}

output "dynamodb_table_arns" {
  value = {
    reservations       = aws_dynamodb_table.reservations.arn
    ticket_stock       = aws_dynamodb_table.ticket_stock.arn
    stock_deductions   = aws_dynamodb_table.stock_deductions.arn
    stock_restore_logs = aws_dynamodb_table.stock_restore_logs.arn
  }
}

output "stock_dynamodb_policy_arn" {
  description = "ECS 태스크 역할(Task Role)에 붙일 DynamoDB 권한 정책"
  value       = aws_iam_policy.stock_dynamodb.arn
}

output "redis_sg_id" {
  value = aws_security_group.redis.id
}

output "redis_host" {
  description = "앱 REDIS_HOST 값. 내부 레코드가 있으면 redis.ticket.internal, 없으면 노드 주소, Redis를 껐으면 null"
  value = !var.enable_redis ? null : (
    var.create_redis_dns_record
    ? "${var.redis_record_name}.${var.internal_domain}"
    : aws_elasticache_cluster.redis[0].cache_nodes[0].address
  )
}

output "redis_port" {
  value = local.redis_port
}

output "stock_container_environment" {
  description = "ECS 컨테이너 정의 environment에 그대로 넣을 재고 쪽 환경 변수 (API·워커 공통)"
  value = concat(
    [
      { name = "TICKETING_STORAGE", value = "dynamodb" },
      { name = "TICKETING_TABLES_RESERVATIONS", value = local.table_names.reservations },
      # 스프링은 환경 변수를 속성에 맞출 때 '-'를 빼고 비교함: ticketing.tables.ticket-stock ← TICKETING_TABLES_TICKETSTOCK
      { name = "TICKETING_TABLES_TICKETSTOCK", value = local.table_names.ticket_stock },
      { name = "TICKETING_TABLES_STOCKDEDUCTIONS", value = local.table_names.stock_deductions },
      { name = "TICKETING_TABLES_STOCKRESTORELOGS", value = local.table_names.stock_restore_logs },
    ],
    var.enable_redis ? [
      {
        name = "REDIS_HOST"
        value = (
          var.create_redis_dns_record
          ? "${var.redis_record_name}.${var.internal_domain}"
          : aws_elasticache_cluster.redis[0].cache_nodes[0].address
        )
      },
      { name = "REDIS_PORT", value = tostring(local.redis_port) },
    ] : []
  )
}
