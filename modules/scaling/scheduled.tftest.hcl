mock_provider "aws" {}

variables {
  sqs_queue_name                     = "reservation"
  worker_backlog_per_task            = 50
  alb_request_count_resource_label   = "app/ticket/0123456789abcdef/targetgroup/api/0123456789abcdef"
  api_requests_per_target_per_minute = 6000
  ecs_cluster_name                   = "ticket"
  api_service_name                   = "ticket-api"
  worker_service_name                = "ticket-worker"
  capacity                           = { api = { min = 1, max = 5 }, worker = { min = 3, max = 10 } }
}

run "disabled" {
  command = plan
  assert {
    condition     = length(aws_appautoscaling_scheduled_action.warm) == 0 && length(aws_appautoscaling_scheduled_action.restore) == 0
    error_message = "No schedule expected"
  }
}

run "opening" {
  command = plan
  variables {
    ticket_opening = { opens_at = "2030-01-01T20:00:00+09:00", api_min = 4, worker_min = 6 }
  }
  assert {
    condition = alltrue([for k, n in { api = 4, worker = 6 } :
      aws_appautoscaling_scheduled_action.warm[k].schedule == "at(2030-01-01T19:55:00)" &&
      aws_appautoscaling_scheduled_action.warm[k].timezone == "Asia/Seoul" &&
      aws_appautoscaling_scheduled_action.warm[k].resource_id == "service/ticket/ticket-${k}" &&
      one(aws_appautoscaling_scheduled_action.warm[k].scalable_target_action).min_capacity == tostring(n) &&
      aws_appautoscaling_scheduled_action.restore[k].schedule == "at(2030-01-01T20:15:00)" &&
      one(aws_appautoscaling_scheduled_action.restore[k].scalable_target_action).min_capacity == tostring(var.capacity[k].min)
    ])
    error_message = "Check KST, services and floors"
  }
}

run "midnight" {
  command = plan
  variables {
    ticket_opening = { opens_at = "2030-01-01T00:03:00+09:00", api_min = 4, worker_min = 6, lead_minutes = 10, restore_after_minutes = 20 }
  }
  assert {
    condition     = aws_appautoscaling_scheduled_action.warm["api"].schedule == "at(2029-12-31T23:53:00)" && aws_appautoscaling_scheduled_action.restore["worker"].schedule == "at(2030-01-01T00:23:00)"
    error_message = "Check date rollover"
  }
}

run "reject_excess" {
  command = plan
  variables {
    ticket_opening = { opens_at = "2030-01-01T20:00:00+09:00", api_min = 6, worker_min = 6 }
  }
  expect_failures = [aws_appautoscaling_scheduled_action.warm["api"]]
}
