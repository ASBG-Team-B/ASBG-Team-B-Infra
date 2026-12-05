############################################
# [예매 처리 · 맹영아] 재고·예매 테이블 접근 권한 (요금 없음)
#
# 앱이 실제로 쓰는 DynamoDB 호출만 허용 (최소 권한)
#   GetItem            예매·재고 조회, TransactGetItems(샤드 스냅샷 읽기)
#   PutItem/UpdateItem 접수, 차감·복구 트랜잭션(TransactWriteItems 안의 Put/Update)
#   ConditionCheckItem 트랜잭션 조건 확인
#   Query              만료 대상 찾기(status-expires_at-index)
# 테이블 생성·삭제, Scan 은 필요 없음 (테이블은 Terraform이 만듦)
#
# → ECS 태스크 역할(Task Role)에 붙임: aws_iam_role_policy_attachment 에 stock_dynamodb_policy_arn 사용
#   (태스크 실행 역할 Execution Role 이 아님)
############################################

data "aws_iam_policy_document" "stock_dynamodb" {
  statement {
    sid    = "StockAndReservationTables"
    effect = "Allow"
    actions = [
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
      "dynamodb:ConditionCheckItem",
      "dynamodb:Query",
    ]
    resources = [
      aws_dynamodb_table.reservations.arn,
      "${aws_dynamodb_table.reservations.arn}/index/*",
      aws_dynamodb_table.ticket_stock.arn,
      aws_dynamodb_table.stock_deductions.arn,
      aws_dynamodb_table.stock_restore_logs.arn,
    ]
  }
}

resource "aws_iam_policy" "stock_dynamodb" {
  name        = "${var.name}-stock-dynamodb"
  description = "Reservation API/worker access to stock and reservation tables"
  policy      = data.aws_iam_policy_document.stock_dynamodb.json
  tags        = var.tags
}
