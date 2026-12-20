resource "aws_appautoscaling_policy" "api" {
  name               = "${var.api_service_name}-requests-per-target"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.api.service_namespace
  resource_id        = aws_appautoscaling_target.api.resource_id
  scalable_dimension = aws_appautoscaling_target.api.scalable_dimension

  target_tracking_scaling_policy_configuration {
    target_value = var.api_requests_per_target_per_minute

    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = var.alb_request_count_resource_label
    }

    # 초기 실험값. 태스크 기동 시간과 부하 테스트 결과에 따라 조정한다.
    scale_out_cooldown = 60
    scale_in_cooldown  = 300
  }
}
