############################################
# 팀 전체 루트: 파트별 모듈을 여기서 하나로 합침
# 각자 modules/<파트>/ 를 만들고, 아래에 module 블록만 추가하면 됨
############################################

locals {
  name = var.name
}

# ---------- [진입/보안 · 천희정] 네트워크 ----------
module "network" {
  source = "../../modules/network"

  name               = local.name
  vpc_cidr           = "10.0.0.0/16"
  azs                = ["ap-northeast-2a", "ap-northeast-2c"]
  enable_nat_gateway = var.enable_nat_gateway
  single_nat_gateway = true
}

# ---------- [진입/보안 · 천희정] k6 → Route 53 → WAF → Internal ALB ----------
module "entry" {
  source = "../../modules/entry"

  name               = local.name
  vpc_id             = module.network.vpc_id
  public_subnet_ids  = module.network.public_subnet_ids
  private_subnet_ids = module.network.private_subnet_ids

  app_port          = var.app_port
  health_check_path = "/health"
  api_path_patterns = ["/api/*"]
  internal_domain   = "ticket.internal"

  rate_limit      = var.waf_rate_limit
  rate_window_sec = 60
  waf_exempt_k6   = var.waf_exempt_k6

  # 로그 파트 연동: 로그 레이크 버킷, WAF Firehose로 직접 연결
  create_alb_log_bucket   = false
  create_waf_cw_log_group = false
  alb_log_bucket_name     = module.logging.log_bucket_name
  waf_log_destination_arn = module.logging.waf_log_destination_arn
}

# ---------- [예매 처리 · 맹영아·이수아·김가은] ----------
# 지금은 재고(DynamoDB 테이블·ElastiCache·권한 정책)만 들어 있음. ECS·SQS·이벤트 입력값은 아래 예시처럼 이어서 추가
module "reservation" {
  source     = "../../modules/reservation"
  depends_on = [module.entry]

  enable_container_insights = var.scaling_capacity != null

  name               = local.name
  vpc_id             = module.network.vpc_id
  private_subnet_ids = module.network.private_subnet_ids

  # Redis(6379)에 접근할 API 태스크 보안 그룹 (워커는 ecs.tf의 redis_from_worker 규칙으로 허용)
  redis_client_sg_ids = [module.entry.ecs_api_sg_id]
  enable_redis        = var.enable_redis
  private_zone_id     = module.entry.private_zone_id

  container_image      = var.container_image
  api_cpu              = var.api_cpu
  api_memory           = var.api_memory
  api_desired_count    = var.api_desired_count
  worker_desired_count = var.worker_desired_count
  api_sg_id            = module.entry.ecs_api_sg_id
  target_group_arn     = module.entry.target_group_arn
  app_port             = var.app_port
}

# ---------- [예매 처리] 예시: 진입/보안 출력값을 이렇게 받아서 사용 ----------
# module "reservation" {
#   source = "../../modules/reservation"
#
#   vpc_id             = module.network.vpc_id
#   private_subnet_ids = module.network.private_subnet_ids
#   api_sg_id          = module.entry.ecs_api_sg_id     # ECS 서비스 security_groups
#   target_group_arn   = module.entry.target_group_arn  # ECS 서비스 load_balancer 블록
#   listener_arn       = module.entry.listener_arn      # depends_on 용
#   container_port     = var.app_port                   # ALB 대상 그룹 포트와 같아야 함
# }
#
# (모듈 안 ECS 서비스 예시)
# resource "aws_ecs_service" "api" {
#   ...
#   network_configuration {
#     subnets         = var.private_subnet_ids
#     security_groups = [var.api_sg_id]
#   }
#   load_balancer {
#     target_group_arn = var.target_group_arn
#     container_name   = "api"
#     container_port   = var.container_port
#   }
# }

# ---------- [스케일링] ECS 확장 대상 ----------
module "scaling" {
  source = "../../modules/scaling"
  count  = var.scaling_capacity == null ? 0 : 1

  ecs_cluster_name    = module.reservation.ecs_cluster_name
  api_service_name    = module.reservation.api_service_name
  worker_service_name = module.reservation.worker_service_name
  capacity = var.scaling_capacity == null ? null : {
    api = {
      min = coalesce(var.scaling_capacity.api.min, var.api_desired_count)
      max = var.scaling_capacity.api.max
    }
    worker = {
      min = coalesce(var.scaling_capacity.worker.min, var.worker_desired_count)
      max = var.scaling_capacity.worker.max
    }
  }

  alb_request_count_resource_label   = module.entry.alb_request_count_resource_label
  api_requests_per_target_per_minute = coalesce(var.api_requests_per_target_per_minute, 6000)

  sqs_queue_name          = module.reservation.sqs_queue_name
  worker_backlog_per_task = coalesce(var.worker_backlog_per_task, 50)

  ticket_opening = var.ticket_opening
}

# ---------- [로그/분석 · 오소원] ----------
module "logging" {
  source = "../../modules/logging"

  name = local.name

  # 앱 지표 CloudWatch 구독은 예매처리(reservation) 모듈이
  # ECS 로그그룹 이름을 output 으로 노출하면 그때 연결. 현재는 ALB, WAF 로그만 수집.
  app_log_group_names = []
}

# ---------- [AI] 트래픽 예측 Lambda ----------
module "ai" {
  source = "../../modules/ai"

  name              = local.name
  forecast_schedule = var.forecast_schedule

  api_latency_anomaly = var.enable_api_latency_anomaly ? {
    alb_arn_suffix          = module.entry.alb_arn_suffix
    target_group_arn_suffix = module.entry.target_group_arn_suffix
  } : null
}
