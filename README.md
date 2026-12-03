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
