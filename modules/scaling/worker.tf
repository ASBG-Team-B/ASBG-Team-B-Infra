resource "aws_appautoscaling_policy" "worker" {
  name               = "${var.worker_service_name}-backlog-per-task"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.worker.service_namespace
  resource_id        = aws_appautoscaling_target.worker.resource_id
  scalable_dimension = aws_appautoscaling_target.worker.scalable_dimension

  target_tracking_scaling_policy_configuration {
    target_value = var.worker_backlog_per_task

    customized_metric_specification {
      # 메인 큐에서 지금 가져갈 수 있는 메시지만 집계한다.
      metrics {
        id          = "visible"
        return_data = false
        metric_stat {
          stat = "Sum"
          metric {
            namespace   = "AWS/SQS"
            metric_name = "ApproximateNumberOfMessagesVisible"
            dimensions {
              name  = "QueueName"
              value = var.sqs_queue_name
            }
          }
        }
      }

      # API 태스크와 아직 기동 중인 Worker는 제외한다.
      metrics {
        id          = "running"
        return_data = false
        metric_stat {
          stat = "Average"
          metric {
            namespace   = "ECS/ContainerInsights"
            metric_name = "RunningTaskCount"
            dimensions {
              name  = "ClusterName"
              value = var.ecs_cluster_name
            }
            dimensions {
              name  = "ServiceName"
              value = var.worker_service_name
            }
          }
        }
      }

      metrics {
        id          = "backlog"
        expression  = "visible / running"
        return_data = true
      }
    }

    # 부하 테스트에서 Worker 기동 시간과 큐 소진 추이를 보고 조정한다.
    scale_out_cooldown = 60
    scale_in_cooldown  = 300
  }
}
