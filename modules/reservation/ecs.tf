data "aws_region" "current" {}

resource "aws_ecs_cluster" "main" {
  name = "${var.name}-cluster"
  tags = var.tags

  dynamic "setting" {
    for_each = var.enable_container_insights ? ["enabled"] : []
    content {
      name  = "containerInsights"
      value = setting.value
    }
  }
}

resource "aws_cloudwatch_log_group" "api" {
  name              = "/ecs/${var.name}/api"
  retention_in_days = 14
  tags              = var.tags
}

resource "aws_cloudwatch_log_group" "worker" {
  name              = "/ecs/${var.name}/worker"
  retention_in_days = 14
  tags              = var.tags
}

# Dedicated security group for the worker (outbound only)
resource "aws_security_group" "worker" {
  name        = "${var.name}-ecs-worker-sg"
  description = "Security group for ECS reservation worker"
  vpc_id      = var.vpc_id
  tags        = var.tags

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Worker -> Redis (6379). Only when Redis is enabled.
resource "aws_vpc_security_group_ingress_rule" "redis_from_worker" {
  count = var.enable_redis ? 1 : 0

  security_group_id            = aws_security_group.redis.id
  referenced_security_group_id = aws_security_group.worker.id
  from_port                    = local.redis_port
  to_port                      = local.redis_port
  ip_protocol                  = "tcp"
  description                  = "Redis from ECS worker"
}
# Task Execution Role (image pull, log delivery)
data "aws_iam_policy_document" "ecs_task_assume" {
  statement {
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
    actions = ["sts:AssumeRole"]
  }
}

resource "aws_iam_role" "ecs_execution" {
  name               = "${var.name}-ecs-execution-role"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "ecs_execution_managed" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# API Task Role: DynamoDB + SQS send
resource "aws_iam_role" "api_task" {
  name               = "${var.name}-ecs-api-task-role"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "api_dynamodb" {
  role       = aws_iam_role.api_task.name
  policy_arn = aws_iam_policy.stock_dynamodb.arn
}

resource "aws_iam_role_policy_attachment" "api_sqs" {
  role       = aws_iam_role.api_task.name
  policy_arn = aws_iam_policy.sqs_api.arn
}

# Worker Task Role: DynamoDB + SQS consume/DLQ
resource "aws_iam_role" "worker_task" {
  name               = "${var.name}-ecs-worker-task-role"
  assume_role_policy = data.aws_iam_policy_document.ecs_task_assume.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "worker_dynamodb" {
  role       = aws_iam_role.worker_task.name
  policy_arn = aws_iam_policy.stock_dynamodb.arn
}

resource "aws_iam_role_policy_attachment" "worker_sqs" {
  role       = aws_iam_role.worker_task.name
  policy_arn = aws_iam_policy.sqs_worker.arn
}

locals {
  # Single source of truth for stock env vars (also exposed as output stock_container_environment)
  stock_container_env = concat(
    [
      { name = "TICKETING_STORAGE", value = "dynamodb" },
      { name = "TICKETING_AWS_REGION", value = data.aws_region.current.name },
      { name = "TICKETING_TABLES_RESERVATIONS", value = local.table_names.reservations },
      { name = "TICKETING_TABLES_TICKETSTOCK", value = local.table_names.ticket_stock },
      { name = "TICKETING_TABLES_STOCKDEDUCTIONS", value = local.table_names.stock_deductions },
      { name = "TICKETING_TABLES_STOCKRESTORELOGS", value = local.table_names.stock_restore_logs },
      # Redis를 끄면(enable_redis = false) 앱 캐시도 끔 → 없는 Redis(localhost:6379)에 접속 시도·경고 로그 폭증 방지
      { name = "TICKETING_STOCK_CACHE_ENABLED", value = tostring(var.enable_redis) },
    ],
    var.enable_redis ? [
      {
        name = "REDIS_HOST"
        value = (
          var.create_redis_dns_record
          ? "${var.redis_record_name}.${var.internal_domain}"
          : aws_elasticache_cluster.redis[0].cache_nodes[0].address
        )
      },
      { name = "REDIS_PORT", value = tostring(local.redis_port) },
    ] : []
  )

  api_container_env = concat(local.stock_container_env, [
    { name = "TICKETING_SQS_RESERVATION_QUEUE_URL", value = aws_sqs_queue.reservation.url },
    { name = "TICKETING_METRICS_SERVICE", value = "api" },
    { name = "TICKETING_EXPIRY_ENABLED", value = "false" },
  ])

  worker_container_env = concat(local.stock_container_env, [
    { name = "TICKETING_SQS_RESERVATION_QUEUE_URL", value = aws_sqs_queue.reservation.url },
    { name = "TICKETING_SQS_RESERVATION_DLQ_URL", value = aws_sqs_queue.reservation_dlq.url },
    { name = "TICKETING_METRICS_SERVICE", value = "worker" },
    { name = "TICKETING_EXPIRY_ENABLED", value = "true" },
    { name = "TICKETING_WORKER_ENABLED", value = "true" },
    { name = "TICKETING_SQS_MAX_NUMBER_OF_MESSAGES", value = "10" },
    { name = "TICKETING_SQS_DLQ_CONSUMER_ENABLED", value = "false" },
  ])
}

resource "aws_ecs_task_definition" "api" {
  family                   = "${var.name}-api"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.api_cpu
  memory                   = var.api_memory
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.api_task.arn
  tags                     = var.tags

  container_definitions = jsonencode([
    {
      name      = "api"
      image     = var.container_image
      essential = true
      portMappings = [
        {
          containerPort = var.app_port
          hostPort      = var.app_port
          protocol      = "tcp"
        }
      ]
      environment = local.api_container_env
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.api.name
          awslogs-region        = data.aws_region.current.name
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])
}

resource "aws_ecs_task_definition" "worker" {
  family                   = "${var.name}-worker"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.worker_cpu
  memory                   = var.worker_memory
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.worker_task.arn
  tags                     = var.tags

  container_definitions = jsonencode([
    {
      name        = "worker"
      image       = var.container_image
      essential   = true
      environment = local.worker_container_env
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          awslogs-group         = aws_cloudwatch_log_group.worker.name
          awslogs-region        = data.aws_region.current.name
          awslogs-stream-prefix = "ecs"
        }
      }
    }
  ])
}

resource "aws_ecs_service" "api" {
  name                              = "${var.name}-api"
  cluster                           = aws_ecs_cluster.main.id
  task_definition                   = aws_ecs_task_definition.api.arn
  desired_count                     = var.api_desired_count
  launch_type                       = "FARGATE"
  health_check_grace_period_seconds = 150
  tags                              = var.tags
  # 생성 후에는 Application Auto Scaling이 조정한 태스크 수를 유지한다.
  lifecycle {
    ignore_changes = [desired_count]
  }


  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [var.api_sg_id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "api"
    container_port   = var.app_port
  }
}

resource "aws_ecs_service" "worker" {
  name            = "${var.name}-worker"
  cluster         = aws_ecs_cluster.main.id
  task_definition = aws_ecs_task_definition.worker.arn
  desired_count   = var.worker_desired_count
  launch_type     = "FARGATE"
  tags            = var.tags
  # 생성 후에는 Application Auto Scaling이 조정한 태스크 수를 유지한다.
  lifecycle {
    ignore_changes = [desired_count]
  }


  network_configuration {
    subnets          = var.private_subnet_ids
    security_groups  = [aws_security_group.worker.id]
    assign_public_ip = false
  }
}

output "ecs_cluster_name" {
  value = aws_ecs_cluster.main.name
}

output "ecs_worker_sg_id" {
  value = aws_security_group.worker.id
}