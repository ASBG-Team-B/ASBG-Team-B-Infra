############################################
# [예매 처리 · 이수아] SQS 접근 권한 (최소 권한)
#
# - API    : 예매 요청 메인 큐에 SendMessage
# - 워커   : 예매 요청 메인 큐 + 전용 DLQ에서 Receive/Delete/ChangeVisibility/GetQueueAttributes
# - ECS 태스크 역할(Task Role)에 연결(실행 역할 Execution Role 아님)
############################################
data "aws_iam_policy_document" "sqs_api" {
  statement {
    sid       = "SendReservationRequest"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.reservation.arn]
  }
}

data "aws_iam_policy_document" "sqs_worker" {
  statement {
    sid    = "ConsumeReservationQueue"
    effect = "Allow"
    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:ChangeMessageVisibility",
      "sqs:GetQueueAttributes",
    ]
    resources = [aws_sqs_queue.reservation.arn]
  }

  # DLQ는 적재(수신 후 삭제)만 필요. 소비는 ticketing.sqs.dlq-consumer-enabled 로 켬
  statement {
    sid       = "ConsumeReservationDlq"
    effect    = "Allow"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage"]
    resources = [aws_sqs_queue.reservation_dlq.arn]
  }
}

resource "aws_iam_policy" "sqs_api" {
  name        = "${var.name}-sqs-api"
  description = "Reservation API: send messages to the reservation queue"
  policy      = data.aws_iam_policy_document.sqs_api.json
  tags        = var.tags
}

resource "aws_iam_policy" "sqs_worker" {
  name        = "${var.name}-sqs-worker"
  description = "Reservation worker: consume reservation queue and DLQ"
  policy      = data.aws_iam_policy_document.sqs_worker.json
  tags        = var.tags
}

output "sqs_api_policy_arn" {
  description = "API 태스크 역할(Task Role)에 붙일 SQS 정책 ARN"
  value       = aws_iam_policy.sqs_api.arn
}

output "sqs_worker_policy_arn" {
  description = "워커 태스크 역할(Task Role)에 붙일 SQS 정책 ARN"
  value       = aws_iam_policy.sqs_worker.arn
}