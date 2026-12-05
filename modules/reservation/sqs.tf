############################################
# [예매 처리 · 이수아] SQS: 예매 요청 큐 + DLQ (표준 큐)
#
# - 예매 요청 메인 큐와 그 실패 메시지를 모으는 전용 DLQ만 구성
#   (다이어그램의 SNS, 소비자 큐, Lambda는 아직 계획 없음)
# - 표준 큐: 재고 차감이 예매 ID 기준 멱등이라 중복 전달돼도 안전
############################################
locals {
  queue_names = {
    main = "${var.name}-reservation-queue"
    dlq  = "${var.name}-reservation-dlq"
  }
}

variable "sqs_visibility_timeout_seconds" {
  description = "워커가 메시지를 가져간 뒤 다른 워커에 안 보이는 시간. 워커 1건 처리 시간보다 길게"
  type        = number
  default     = 60
}

variable "sqs_retention_seconds" {
  description = "메인 큐 메시지 보관 기간(초). 기본 4일"
  type        = number
  default     = 345600
}

variable "sqs_dlq_retention_seconds" {
  description = "DLQ 메시지 보관 기간(초). 원인 분석·재처리 시간을 위해 최대 14일"
  type        = number
  default     = 1209600
}

variable "sqs_max_receive_count" {
  description = "이 횟수만큼 처리에 실패하면 DLQ로 이동"
  type        = number
  default     = 5
}

# 예매 요청 큐 전용 DLQ
resource "aws_sqs_queue" "reservation_dlq" {
  name                      = local.queue_names.dlq
  message_retention_seconds = var.sqs_dlq_retention_seconds
  sqs_managed_sse_enabled   = true
  tags                      = merge(var.tags, { Name = local.queue_names.dlq })
}

# 예매 요청 메인 큐
resource "aws_sqs_queue" "reservation" {
  name                       = local.queue_names.main
  visibility_timeout_seconds = var.sqs_visibility_timeout_seconds
  message_retention_seconds  = var.sqs_retention_seconds
  receive_wait_time_seconds  = 20
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.reservation_dlq.arn
    maxReceiveCount     = var.sqs_max_receive_count
  })

  tags = merge(var.tags, { Name = local.queue_names.main })
}

output "sqs_queue_url" {
  description = "예매 요청 메인 큐 URL"
  value       = aws_sqs_queue.reservation.url
}

output "sqs_queue_arn" {
  description = "예매 요청 메인 큐 ARN"
  value       = aws_sqs_queue.reservation.arn
}

output "sqs_dlq_url" {
  description = "예매 요청 큐 전용 DLQ URL"
  value       = aws_sqs_queue.reservation_dlq.url
}

output "sqs_dlq_arn" {
  description = "예매 요청 큐 전용 DLQ ARN"
  value       = aws_sqs_queue.reservation_dlq.arn
}