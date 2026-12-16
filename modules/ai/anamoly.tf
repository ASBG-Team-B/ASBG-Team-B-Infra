variable "api_latency_anomaly" {
  description = "ALB and target group dimensions for the API p95 latency alarm."
  type = object({
    alb_arn_suffix          = string
    target_group_arn_suffix = string
  })
  default = null
}

resource "aws_cloudwatch_metric_alarm" "api_latency_anomaly" {
  count = var.api_latency_anomaly == null ? 0 : 1

  alarm_name          = "${var.name}-api-latency-p95-anomaly"
  alarm_description   = "API target response time p95 exceeded its expected range."
  comparison_operator = "GreaterThanUpperThreshold"
  threshold_metric_id = "band"
  evaluation_periods  = 2
  datapoints_to_alarm = 1
  treat_missing_data  = "missing"
  actions_enabled     = false

  metric_query {
    id          = "latency"
    return_data = true

    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "TargetResponseTime"
      stat        = "p95"
      period      = 60

      dimensions = {
        LoadBalancer = var.api_latency_anomaly.alb_arn_suffix
        TargetGroup  = var.api_latency_anomaly.target_group_arn_suffix
      }
    }
  }

  metric_query {
    id          = "band"
    expression  = "ANOMALY_DETECTION_BAND(latency, 2)"
    label       = "Expected API p95 latency"
    return_data = true
  }
}