resource "aws_appautoscaling_target" "api" {
  service_namespace  = "ecs"
  resource_id        = "service/${var.ecs_cluster_name}/${var.api_service_name}"
  scalable_dimension = "ecs:service:DesiredCount"
  min_capacity       = var.capacity.api.min
  max_capacity       = var.capacity.api.max
}

resource "aws_appautoscaling_target" "worker" {
  service_namespace  = "ecs"
  resource_id        = "service/${var.ecs_cluster_name}/${var.worker_service_name}"
  scalable_dimension = "ecs:service:DesiredCount"
  min_capacity       = var.capacity.worker.min
  max_capacity       = var.capacity.worker.max
}
