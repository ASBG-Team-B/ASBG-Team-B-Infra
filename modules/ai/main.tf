terraform {
  required_version = ">= 1.6"

  required_providers {
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.60, < 7.0"
    }
  }
}

variable "name" {
  description = "Prefix for resources in the team environment."
  type        = string
}

locals {
  function_name = "${var.name}-forecast"
}

data "archive_file" "forecast" {
  type        = "zip"
  output_path = "${path.root}/.terraform/${local.function_name}.zip"

  source {
    content  = file("${path.module}/forecast/handler.py")
    filename = "handler.py"
  }

  source {
    content  = file("${path.module}/forecast/forecast.py")
    filename = "forecast.py"
  }
}

resource "aws_cloudwatch_log_group" "forecast" {
  name              = "/aws/lambda/${local.function_name}"
  retention_in_days = 14
}

resource "aws_iam_role" "forecast" {
  name = "${local.function_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "forecast_logs" {
  name = "write-forecast-logs"
  role = aws_iam_role.forecast.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "logs:CreateLogStream",
        "logs:PutLogEvents",
      ]
      Resource = "${aws_cloudwatch_log_group.forecast.arn}:log-stream:*"
    }]
  })
}

resource "aws_lambda_function" "forecast" {
  function_name    = local.function_name
  role             = aws_iam_role.forecast.arn
  runtime          = "python3.12"
  handler          = "handler.lambda_handler"
  filename         = data.archive_file.forecast.output_path
  source_code_hash = data.archive_file.forecast.output_base64sha256

  depends_on = [aws_iam_role_policy.forecast_logs]
}
