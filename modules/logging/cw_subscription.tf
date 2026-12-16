# CloudWatch Logs 구독 필터: 앱 지표 로그 그룹 → 앱 Firehose
# - ECS 로그 그룹이 api/worker 2개라 각각에 필터를 건다.
# - app_log_group_names 가 비면(ECS 파트 배포 전) 만들지 않음


data "aws_iam_policy_document" "cwlogs_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["logs.${local.region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cwlogs_to_firehose" {
  name               = "${var.name}-cwlogs-fh"
  assume_role_policy = data.aws_iam_policy_document.cwlogs_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "cwlogs_to_firehose" {
  statement {
    actions   = ["firehose:PutRecord", "firehose:PutRecordBatch"]
    resources = [aws_kinesis_firehose_delivery_stream.app.arn]
  }
}

resource "aws_iam_role_policy" "cwlogs_to_firehose" {
  name   = "${var.name}-cwlogs-fh"
  role   = aws_iam_role.cwlogs_to_firehose.id
  policy = data.aws_iam_policy_document.cwlogs_to_firehose.json
}

resource "aws_cloudwatch_log_subscription_filter" "app_metrics" {
  for_each        = toset(var.app_log_group_names)
  name            = "${var.name}-stock-metrics"
  log_group_name  = each.value
  filter_pattern  = var.metric_filter_pattern
  destination_arn = aws_kinesis_firehose_delivery_stream.app.arn
  role_arn        = aws_iam_role.cwlogs_to_firehose.arn
  distribution    = "ByLogStream"
}
