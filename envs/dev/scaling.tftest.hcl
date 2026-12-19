mock_provider "aws" {
  # 로깅 모듈은 계획 단계에서 IAM 정책 문서를 JSON으로 파싱한다.
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = jsonencode({ Version = "2012-10-17", Statement = [] })
    }
  }
}
mock_provider "archive" {}
variables {
  container_image = "example.invalid/test:v1"
}
run "enabled_by_default" {
  command = plan
  assert {
    condition     = output.scaling.enabled && output.scaling.services.api.baseline.min == 1 && output.scaling.services.worker.baseline.min == 1 && length(output.scaling.schedule) == 0 && output.scaling.services.api.requests_per_target_per_minute == 6000 && output.scaling.services.worker.backlog_per_task == 50
    error_message = "기본 설정은 API와 Worker 각각 1개부터 예약 없이 확장해야 합니다."
  }
}
run "use_existing_counts" {
  command = plan
  variables {
    api_desired_count    = 2
    worker_desired_count = 3
  }
  assert {
    condition     = output.scaling.services.api.baseline.min == 2 && output.scaling.services.worker.baseline.min == 3
    error_message = "기본 최소 수는 기존 서비스 설정을 따라야 합니다."
  }
}
run "disabled" {
  command = plan
  variables {
    scaling_capacity = null
  }
  assert {
    condition     = !output.scaling.enabled && output.scaling.services == null && output.scaling.schedule == null
    error_message = "disabled"
  }
}
run "combined" {
  command = plan
  variables {
    scaling_capacity                   = { api = { min = 1, max = 5 }, worker = { min = 3, max = 10 } }
    api_requests_per_target_per_minute = 6000
    worker_backlog_per_task            = 50
    ticket_opening                     = { opens_at = "2030-01-15T20:00:00+09:00", api_min = 4, worker_min = 6 }
    forecast_schedule                  = { invoke_at = "2030-01-15T19:30:00", event_id = "test", opens_at = "2030-01-15T20:00:00+09:00", scenario_rps = 400 }
  }
  assert {
    condition     = output.scaling.enabled && output.scaling.schedule.api.warm_min == 4 && output.scaling.schedule.worker.restore_min == 3 && output.scaling.services.api.requests_per_target_per_minute == 6000 && output.scaling.services.worker.backlog_per_task == 50
    error_message = "combined"
  }
}
run "missing_capacity" {
  command = plan
  variables {
    scaling_capacity = null
    ticket_opening   = { opens_at = "2030-01-15T20:00:00+09:00", api_min = 4, worker_min = 6 }
  }
  expect_failures = [output.scaling]
}

run "tracking_only" {
  command = plan
  variables {
    scaling_capacity                   = { api = { min = 1, max = 5 }, worker = { min = 3, max = 10 } }
    api_requests_per_target_per_minute = 6000
    worker_backlog_per_task            = 50
  }
  assert {
    condition     = output.scaling.enabled && length(output.scaling.schedule) == 0 && output.scaling.services.worker.baseline.max == 10
    error_message = "Target Tracking만 설정하면 예약 목록은 비어 있어야 합니다."
  }
}
