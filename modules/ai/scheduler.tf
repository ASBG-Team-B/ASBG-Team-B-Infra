variable "forecast_schedule" {
  description = "Optional one-time forecast invocation in Asia/Seoul."
  type = object({
    invoke_at    = string
    event_id     = string
    opens_at     = optional(string)
    past_peaks   = optional(list(number), [])
    scenario_rps = optional(number)
  })
  default = null

  validation {
    condition = var.forecast_schedule == null ? true : (
      can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}$", var.forecast_schedule.invoke_at)) &&
      can(formatdate("YYYY", "${var.forecast_schedule.invoke_at}Z")) &&
      try(trimspace(var.forecast_schedule.event_id) != "", false)
    )
    error_message = "The forecast schedule requires a valid Asia/Seoul invoke_at in YYYY-MM-DDTHH:MM:SS format and a nonempty event_id."
  }
}

locals {
  forecast_schedule_count = var.forecast_schedule == null ? 0 : 1
}

resource "aws_scheduler_schedule_group" "forecast" {
  count = local.forecast_schedule_count
  name  = local.function_name
}

resource "aws_iam_role" "forecast_scheduler" {
  count = local.forecast_schedule_count
  name  = "${local.function_name}-scheduler"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "scheduler.amazonaws.com" }
      Condition = {
        ArnEquals = { "aws:SourceArn" = aws_scheduler_schedule_group.forecast[count.index].arn }
      }
    }]
  })
}

resource "aws_iam_role_policy" "forecast_scheduler" {
  count = local.forecast_schedule_count
  name  = "invoke-forecast-lambda"
  role  = aws_iam_role.forecast_scheduler[count.index].name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "lambda:InvokeFunction"
      Resource = aws_lambda_function.forecast.arn
    }]
  })
}

resource "aws_scheduler_schedule" "forecast" {
  count      = local.forecast_schedule_count
  name       = local.function_name
  group_name = aws_scheduler_schedule_group.forecast[count.index].name

  schedule_expression          = "at(${var.forecast_schedule.invoke_at})"
  schedule_expression_timezone = "Asia/Seoul"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.forecast.arn
    role_arn = aws_iam_role.forecast_scheduler[count.index].arn
    input = jsonencode({
      event_id     = var.forecast_schedule.event_id
      opens_at     = var.forecast_schedule.opens_at
      past_peaks   = var.forecast_schedule.past_peaks
      scenario_rps = var.forecast_schedule.scenario_rps
    })
  }

  depends_on = [aws_iam_role_policy.forecast_scheduler]
}
