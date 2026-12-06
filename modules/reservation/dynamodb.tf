############################################
# [예매 처리 · 맹영아] DynamoDB 테이블 4개 (재고 차감·복구, 예매 원장)
#
# 앱 코드: ASBG-Team-B-BE  ticket-ecs-sqs-work/infra/dynamo/TableDefinitions.java 와 같은 키 구조
# - 키 속성만 정의하고, 나머지 속성(status, remaining 등)은 앱이 쓸 때 넣음
# - 모두 온디맨드(PAY_PER_REQUEST): 켜 두기만 하면 거의 0원, 요청 수·저장 용량만큼 과금
# - 테이블 이름은 팀 규칙대로 var.name 접두어 → 앱에는 TICKETING_TABLES_* 환경 변수로 전달
#   (outputs.tf 의 stock_container_environment 를 ECS 컨테이너 정의에 그대로 넣으면 됨)
############################################

locals {
  table_names = {
    reservations       = "${var.name}-reservations"
    ticket_stock       = "${var.name}-ticket-stock"
    stock_deductions   = "${var.name}-stock-deductions"
    stock_restore_logs = "${var.name}-stock-restore-logs"
  }
}

# ① 예매 원장. PENDING → CONFIRMED / FAILED → PAID / EXPIRED / CANCELLED_RESTORED
resource "aws_dynamodb_table" "reservations" {
  name         = local.table_names.reservations
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "reservation_id"

  attribute {
    name = "reservation_id"
    type = "S"
  }
  attribute {
    name = "user_id"
    type = "S"
  }
  attribute {
    name = "updated_at"
    type = "S"
  }
  attribute {
    name = "status"
    type = "S"
  }
  attribute {
    name = "expires_at"
    type = "S"
  }

  # "내 예매 목록"
  global_secondary_index {
    name            = "user_id-updated_at-index"
    hash_key        = "user_id"
    range_key       = "updated_at"
    projection_type = "ALL"
  }

  # 만료 스케줄러: status = CONFIRMED AND expires_at <= 지금 인 예매 찾기
  # expires_at 이 있는 예매만 들어가는 희소 인덱스. 키만 담고, 처리는 restore() 가 조건부로 다시 확인
  global_secondary_index {
    name            = "status-expires_at-index"
    hash_key        = "status"
    range_key       = "expires_at"
    projection_type = "KEYS_ONLY"
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection

  tags = merge(var.tags, { Name = local.table_names.reservations })
}

# ④ 샤딩된 재고. pk = "{ticketItemId}#{샤드번호}" 또는 "{ticketItemId}#META"
resource "aws_dynamodb_table" "ticket_stock" {
  name         = local.table_names.ticket_stock
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pk"

  attribute {
    name = "pk"
    type = "S"
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection

  tags = merge(var.tags, { Name = local.table_names.ticket_stock })
}

# ⑤ 차감 기록 (멱등성). 예매당 1건, 샤드별 차감 수량(allocations)을 남겨 복구 때 그대로 되돌림
resource "aws_dynamodb_table" "stock_deductions" {
  name         = local.table_names.stock_deductions
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "reservation_id"

  attribute {
    name = "reservation_id"
    type = "S"
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection

  tags = merge(var.tags, { Name = local.table_names.stock_deductions })
}

# ② 재고 복구 이력. 예매당 1건
resource "aws_dynamodb_table" "stock_restore_logs" {
  name         = local.table_names.stock_restore_logs
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "reservation_id"

  attribute {
    name = "reservation_id"
    type = "S"
  }

  deletion_protection_enabled = var.dynamodb_deletion_protection

  tags = merge(var.tags, { Name = local.table_names.stock_restore_logs })
}
