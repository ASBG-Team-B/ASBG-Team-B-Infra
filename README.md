# 2팀 티켓 예매 인프라 (Terraform)

팀 아키텍처 그림 기준. 파트별로 `modules/<파트>/`를 만들고 `envs/dev/main.tf`에서 하나로 합친다.

```
infra/
├── envs/dev/            # 팀 전체 루트 (모듈을 여기서 합침)
│   ├── main.tf
│   ├── variables.tf / outputs.tf / versions.tf
│   └── terraform.tfvars.example
├── modules/
│   ├── network/         # [진입/보안] VPC, 서브넷 2a/2c, IGW, NAT, S3·DynamoDB 엔드포인트
│   ├── entry/           # [진입/보안] SG 체인, Internal ALB, Route 53, WAF, k6 EC2
│   ├── reservation/     # [예매 처리] ECS API/워커, SQS, Redis, DynamoDB, SNS/Lambda/DLQ
│   ├── scaling/         # [스케일링] Application Auto Scaling
│   └── logging/ ai/     # [로그/분석] [AI]
(k6 스크립트는 레포 루트의 load-test/k6/)
```

## 진입/보안 구성 (천희정)

| 리소스 | 설정 | 이유 |
|---|---|---|
| VPC | 10.0.0.0/16, Public 10.0.0-1.0/24, Private 10.0.10-11.0/24 (2a, 2c) | 그림의 Private 2a/2c + k6·NAT용 Public |
| NAT | 1개 (2a) | 비용 절감. 테스트 안 할 땐 `enable_nat_gateway=false` |
| Gateway 엔드포인트 | S3, DynamoDB | 무료, NAT 비용 줄임 |
| k6 EC2 | Public 2a, c6i.large, 고정 EIP, 인바운드 없음, SSM 접속 | 서비스와 분리해 측정 왜곡 방지 |
| Route 53 | Private Hosted Zone `ticket.internal`, `api.ticket.internal` → ALB | VPC 안에서만 조회, ALB 재생성해도 주소 고정 |
| WAF | Regional(서울), ALB에 부착. Common + KnownBadInputs + IP당 1분 300회(429) | 과도한 요청 차단 |
| WAF 예외 | k6 **사설 IP** | Internal ALB라 k6 요청이 사설 IP로 들어옴 |
| Internal ALB | Private 2a/2c, HTTP:80, `/api/*`·`/health` → 대상 그룹, 그 외 404 | 인터넷 비노출, 다중 AZ |
| 대상 그룹 | IP 타입, 헬스체크 /health 10초, 등록 해제 30초, Least Outstanding Requests | Fargate용, 빠른 제외·축소 |
| SG 체인 | k6 → ALB(80) → ECS(app_port) | 정해진 경로로만 통신 |
| 로그 | ALB 액세스 로그 → S3, WAF 로그 → Firehose(로그 파트) 또는 CloudWatch | |

> 역할표의 "CloudFront + WAF"는 팀 그림(Internal ALB, CloudFront 없음)에 맞춰 **Route 53 Private Hosted Zone + Regional WAF**로 구현함.

## 예매 처리 – 재고 구성 (맹영아)

`modules/reservation/` 중 재고 쪽 파일: `dynamodb.tf`, `elasticache.tf`, `iam_stock.tf`

| 리소스 | 설정 | 이유 |
|---|---|---|
| DynamoDB 4개 | `<name>-reservations`, `-ticket-stock`, `-stock-deductions`, `-stock-restore-logs`, 온디맨드 | 커넥션 없는 HTTP API + 요청 단위 과금 → 워커가 늘어도 DB가 병목·고정비가 되지 않음 |
| GSI | `reservations`: `user_id-updated_at-index`(내 예매 목록), `status-expires_at-index`(만료 대상 찾기, KEYS_ONLY) | 만료 스케줄러가 테이블 전체를 훑지 않음 |
| ElastiCache | Redis 7.1, `cache.t4g.micro` 1개, 복제본·백업 없음, TLS 끔, **기본 꺼짐**(`enable_redis`) | 판매 판단은 DynamoDB가 하므로 캐시가 비어도 예매는 계속됨. 켜 둔 시간만큼 과금이라 테스트 날만 켬 |
| Redis 보안 그룹 | 6379는 `redis_client_sg_ids`(ECS 태스크 SG)에서만 | 정해진 경로로만 통신 |
| Redis 내부 주소 | `redis.ticket.internal` (Private Hosted Zone CNAME) | ElastiCache를 다시 만들어도 `REDIS_HOST`가 그대로 |
| IAM 정책 | `<name>-stock-dynamodb`: GetItem·PutItem·UpdateItem·ConditionCheckItem·Query (4개 테이블과 인덱스만) | 최소 권한. 테이블 생성·삭제·Scan 없음 |
| DynamoDB 엔드포인트 | (network 모듈의 Gateway 엔드포인트 사용) | ECS → DynamoDB가 NAT를 거치지 않음 |

ECS 태스크 정의에는 `stock_container_environment` 출력값을 `environment`에 그대로 넣으면 됩니다.

| 환경 변수 | 값 |
|---|---|
| `TICKETING_STORAGE` | `dynamodb` (API·워커 모든 태스크 같은 값) |
| `TICKETING_TABLES_RESERVATIONS` · `_TICKETSTOCK` · `_STOCKDEDUCTIONS` · `_STOCKRESTORELOGS` | 위 테이블 이름 (스프링 규칙상 `-` 없이 붙여 씀) |
| `REDIS_HOST` / `REDIS_PORT` | `redis.ticket.internal` / `6379` (`enable_redis = true`일 때만) |
| `DYNAMODB_ENDPOINT` | 넣지 않음 (비어 있으면 실제 AWS + 태스크 역할로 접속) |

## 실행 순서

```bash
cd infra/envs/dev
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan
terraform apply          # network → entry 순으로 자동 생성
terraform output         # 팀에 공유할 값
```

## 팀에 공유할 값 (`terraform output`)

| 받는 파트 | 값 | 쓰는 곳 |
|---|---|---|
| 전체 | `vpc_id`, `private_subnet_ids` | 모든 VPC 리소스 |
| 예매 처리 | `target_group_arn` | `aws_ecs_service.load_balancer` |
| 예매 처리 | `ecs_api_sg_id` | `aws_ecs_service.network_configuration.security_groups` |
| 예매 처리 | `app_port`(기본 8080), `/health` | 컨테이너 포트, 200 응답 엔드포인트 |
| 스케일링 | `alb_request_count_resource_label` | `ALBRequestCountPerTarget` 의 `resource_label` |
| 전체 | `api_url` = `http://api.ticket.internal` | k6, 내부 테스트 |
| 로그/분석 | 로그 버킷 이름, Firehose ARN을 **받아서** `alb_log_bucket_name`, `waf_log_destination_arn`에 입력 | |
| 예매 처리(ECS) | `stock_container_environment` | API·워커 컨테이너 정의 `environment` |
| 예매 처리(ECS) | `stock_dynamodb_policy_arn` | ECS **태스크 역할**에 붙이는 DynamoDB 권한 |
| 전체 | `dynamodb_table_names`, `redis_host` | 확인·디버깅용 |

## 다른 파트와 합치는 방법

1. 한 Git 저장소, 파트별 브랜치 (`feat/entry`, `feat/reservation` …) → PR로 `main`에 합침
2. 각자 `modules/<파트>/`만 수정. `envs/dev/main.tf`에는 자기 `module` 블록만 추가
3. 다른 파트 값은 하드코딩하지 말고 `module.network.*`, `module.entry.*` 출력으로 받기 (`main.tf` 예시 참고)
4. 상태 파일은 S3 백엔드 하나를 같이 씀 (`versions.tf` 주석 해제). `apply`는 한 번에 한 명
5. 이름 충돌 방지: 모든 리소스 이름은 `var.name` 접두어 사용

> 로그 파트 버킷을 ALB 로그에 쓰면, 그 버킷 정책에 ELB 로그 전송 허용(`modules/entry/alb.tf`의 정책)과 같은 내용을 넣어야 함.
> WAF 로그용 Firehose 이름은 반드시 `aws-waf-logs-`로 시작.

## 테스트

```bash
# k6 접속 (SSH 키 불필요)
aws ssm start-session --target $(terraform output -raw k6_instance_id)

# k6 서버 안에서
source /opt/k6/env.sh
curl -i $TARGET_URL/health
#  503 → ALB까지는 도착, 아직 등록된 Task 없음 (예매 API 붙기 전 정상)
#  200 → 예매 API까지 연결 완료
#  404 → 규칙에 없는 경로
k6 run smoke.js
k6 run -e RATE_MAX=500 load.js
```

**WAF 차단 테스트**: `waf_exempt_k6 = false` → `terraform apply` → `k6 run waf-block-test.js` → `waf_blocked_429` 카운트 확인 → 다시 `true`로 되돌리기.

k6 스크립트는 `scp` 대신 SSM 세션에서 `cat > load.js` 로 붙여넣거나, S3에 올려 `aws s3 cp`로 받기(그 경우 k6 IAM 역할에 S3 읽기 권한 추가).

## 비용 주의

- NAT Gateway, ALB, k6 EC2, EIP는 켜져 있는 동안 계속 과금
- 테스트 끝나면 `terraform destroy`, 또는 최소 `enable_nat_gateway = false`
- ElastiCache도 켜 둔 시간만큼 과금 → 테스트 끝나면 `enable_redis = false`로 apply (DynamoDB 온디맨드는 켜 두기만 하면 거의 0원)
  - Redis를 끄기 전에 ECS 태스크 정의에서 `REDIS_HOST`·`REDIS_PORT`를 빼고 재배포 (그대로 두면 없는 주소를 계속 찾음. 판매 판단은 DynamoDB라 예매는 계속되지만 캐시 조회가 실패함)
- `terraform destroy`는 DynamoDB 테이블과 그 안의 예매·재고 데이터까지 지움 (다시 만들어도 데이터는 복구 안 됨). 남겨야 할 데이터가 생기면 `envs/dev/main.tf`의 `module "reservation"`에 `dynamodb_deletion_protection = true`를 넣고 apply
