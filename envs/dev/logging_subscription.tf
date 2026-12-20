# 앱 지표 구독: reservation ECS 로그그룹 → logging 앱 Firehose
# 루트에서 연결해 모듈 순환(logging→reservation→entry→logging)을 피한다.
resource "aws_cloudwatch_log_subscription_filter" "app_metrics" {
  for_each = toset([
    module.reservation.api_log_group_name,
    module.reservation.worker_log_group_name,
  ])

  name            = "${local.name}-stock-metrics"
  log_group_name  = each.value
  filter_pattern  = module.logging.metric_filter_pattern
  destination_arn = module.logging.app_metrics_firehose_arn
  role_arn        = module.logging.cwlogs_to_firehose_role_arn
  distribution    = "ByLogStream"
}