# 대시보드 패널 명세

> 로그/분석 파트 담당: 오소원. 시각화 도구(Managed Grafana / CloudWatch 대시보드 / QuickSight)에
> 종속되지 않도록, 각 패널을 "측정 목적 + 데이터 쿼리 + 시각화 형식 + 해석 기준"의 조합으로 정의한다.
> 데이터소스는 Athena(`athena/queries/*.sql`)이며, 앱 지표 기반 쿼리(P1~P10)의 집계 로직은 실데이터로 검증을 완료하였다. ALB·WAF 쿼리(P11·P12)는 실샘플 검증 예정이다.
>
> 데이터 선행조건: P1~P10은 앱 지표 CloudWatch 구독이 연결돼 `app_metrics`에 데이터가 적재돼야 동작하며(현재 `envs/dev`는 `app_log_group_names = []`로 미연결), P11·P12는 ALB/WAF 테이블 DDL 수동 실행이 선행돼야 한다. 아래 "선행조건 / 다음 단계" 참조.

## 설계 원칙
1. 3대 목표를 상단부터 순차 배치하여 가독성을 확보한다 — ① 개요 → ② 스케일링/지연(목표1) → ③ 재고 정합성(목표2) → ④ 병목/샤드(목표3) → ⑤ 보안/인프라.
2. 회차(run_id) 단위로 분석한다 — 상단에 `$run_id` 변수(드롭다운)를 두고, 회차에 종속되는 패널(P5·P6·P7·P8·P10)은 쿼리의 `{{RUN_ID}}` 자리에 이를 대응시킨다. 다만 모든 패널이 이에 묶이지는 않는다: 회차 비교(P9)와 시계열·보안 패널(P11·P12)은 예외이며, P1~P4는 전 회차 결과에서 해당 `$run_id` 행을 선택한다. P7·P8은 차감만 회차에 묶이고 복구는 당일 전체다(③ 주 참조).
3. 모든 수치의 출처를 명시한다 — 각 패널의 값은 아래 "쿼리" 열의 SQL에서 산출되며, 임의 값은 포함하지 않는다.
4. 평균이 아닌 상위 백분위(p95/p99)를 중심으로 관측한다 — 부하 집중 시 가장 먼저 저하되는 지표이기 때문이다.

## 공통 설정
| 항목 | 값 |
|---|---|
| 데이터소스 | Amazon Athena (워크그룹 = 로깅 모듈 생성 WG, DB = `ticketing_logs`) |
| 변수 `$run_id` | `SELECT DISTINCT run_id FROM app_metrics WHERE dt=$date AND run_id<>'none'` 으로 채우는 드롭다운 |
| 변수 `$date` | 분석할 부하 테스트 날짜(파티션 `dt`). 모든 쿼리의 `dt = date_format(current_date, …)`를 이 값으로 치환해 과거 회차도 조회한다. app/waf 테이블은 `yyyy-MM-dd`, ALB 테이블은 `yyyy/MM/dd` 포맷이므로 치환 시 포맷을 구분한다. 당일 분석이면 `current_date`를 그대로 둔다. |
| 시간 범위 | 선택한 날짜(`$date`) 안에서 분석 대상 k6 부하 구간 (smoke/warmup 제외). 타임라인 패널은 `ts`/`time` 기준으로 추가 필터한다. |
| 자동 갱신 | 발표 및 사후 분석 용도이므로 상시 폴링은 불필요하며, 수동 갱신 또는 30초 주기를 권장한다(스캔 과금 절감). |

---

## 패널 목록

### ① 개요 — 회차 성과 KPI (상단 stat 타일 행)
> 소스: `queries/run_summary.sql`. 이 쿼리는 전 회차를 회차·서비스별로 반환하므로(`{{RUN_ID}}` 자리표시자 없음), P1~P4 stat 타일은 Grafana에서 `$run_id` 행을 선택하거나 쿼리에 `AND run_id = '{{RUN_ID}}'` 필터를 추가해 해당 회차 한 줄만 표시한다.

| ID | 패널 | 측정 목적 | 시각화 | 단위/표시 | 해석 |
|---|---|---|---|---|---|
| P1 | 총 처리량 | 회차별 총 처리 건수 | Stat | `ops` 정수 | 부하 규모 파악 |
| P2 | 확정·매진 | 확정 및 매진 비율 | Stat (2값) | `confirmed` / `sold_out` | 확정 건수와 재고 일치 여부 확인 |
| P3 | p95·p99 지연 | 상위 백분위 응답 지연 | Stat (2값) | ms, 임계색(예: p95>150ms 경고) | 부하 집중 시 응답 저하 정도 |
| P4 | 총 경합 | 쓰기 충돌 총량 | Stat | `conflicts` 정수 | 경합 수준 확인 |

### ② 스케일링 및 지연 추이 (목표1·3)
| ID | 패널 | 측정 목적 | 쿼리 | 시각화 | 축/단위 | 해석 |
|---|---|---|---|---|---|---|
| P5 | 분당 처리량·p95 지연 | 시간 경과에 따른 지연 변화 | `latency_timeline.sql` | Time series (이중 축) | 좌=ops, 우=p95 ms | 지연이 급증 후 회복하면 스케일링 효과(목표1)일 수 있으나 지연만으로 단정하지 않는다 — 요청 부하가 줄어 회복됐을 수도 있으므로 CloudWatch의 요청 수·태스크 수와 대조해 태스크 증가에 따른 회복인지 확인한다. 회복되지 않으면 확장이 부하를 따라가지 못한 것으로 해석한다 |
| P6 | 분당 경합 추이 | 특정 구간의 경합 집중 여부 | `latency_timeline.sql` (`conflicts`) | Time series | conflicts/min | P5의 지연 급증 구간과 동일 시점에 경합이 증가하는지 대조한다 |

> 데이터소스 경계: ECS 태스크 수, SQS 큐 깊이, CPU 사용률은 본 파트의 Athena 테이블에 포함되지 않는다(스케일링·예매 처리 파트의 CloudWatch 지표).
> 동일 대시보드에 CloudWatch 데이터소스의 태스크 수 패널을 P5와 병치하면 "지연 증가 → 태스크 증가 → 지연 감소"의 인과를 완성할 수 있다. 본 파트의 Athena 패널은 그 결과(지연·처리량)를 담당한다.

### ③ 재고 정합성 (목표2)
| ID | 패널 | 측정 목적 | 쿼리 | 시각화 | 해석 |
|---|---|---|---|---|---|
| P7 | 아이템별 차감·복구 | 순판매량과 재고 일치 여부 | `soldout_integrity.sql` | Table | net_sold_qty = confirmed_qty − restored_qty. 재고 파트의 DynamoDB 초기 재고와 대조하여 교차검증한다 |
| P8 | 오버셀링 가드 | 재고 수량 준수 여부 | `soldout_integrity.sql` (+ 외부 capacity) | Stat | net_sold_qty를 아이템별 초기 재고(capacity)와 비교해 이하이면 정상, 초과 시 오버셀링 경보(임계색). capacity 출처는 아래 주 참조 |

> 차감(deduct)은 선택 회차(`$run_id`)로 필터되지만, 복구(restore)는 `run_id='none'`이라 당일 전체로 집계된다. 회차별 전용 아이템을 쓰면 차감은 회차 격리가 되나 복구는 그렇지 않다 — 선택 회차가 차감하지 않은 아이템에 복구가 있으면 FULL OUTER JOIN으로 그 행이 남아 `net_sold_qty`가 음수로 나타난다. 이는 선택 회차에 매칭되지 않은(unmatched) 복구일 뿐 곧바로 이상은 아니다 — 다른 회차가 정상적으로 차감·복구한 건이 당일 전체 복구 집계에 섞인 것일 수 있다. 전 회차 차감과 대조해 어느 회차도 차감하지 않은 아이템의 복구일 때만 진짜 고아 복구(재고 복구 로직 이상)로 판정한다. P8은 음수가 capacity를 넘지 않으므로 이 행에는 경보하지 않는다. 회차 한정 뷰가 필요하면 P7·P8을 선택 회차가 차감한 아이템으로 제한하고, 복구는 `$run_id`에 묶이지 않는 별도 당일 전체 뷰로 본다.
>
> P8 임계값의 재고(capacity)는 Athena에 없다 — `app_metrics`에도, `soldout_integrity.sql` 결과(net_sold_qty)에도 아이템별 초기 재고 컬럼이 없다. capacity의 유일한 출처는 재고 파트의 DynamoDB `ticket-stock` 테이블이며 조인 키는 `ticket_item_id`다. 대시보드로 들여오는 방법은 (a) 발표 회차의 아이템별 초기 재고를 패널 임계값/변수로 수동 입력하거나, (b) `ticket-stock` 초기 재고를 CSV로 내보내 Athena 외부 테이블로 올린 뒤 `ticket_item_id`로 조인한다. 임계 규칙: `net_sold_qty > capacity`이면 오버셀링 경보.

### ④ 병목 및 샤드 비교 (목표3 · 발표 핵심)
| ID | 패널 | 측정 목적 | 쿼리 | 시각화 | 해석 |
|---|---|---|---|---|---|
| P9 | 샤드 수별 비교 | 샤드 수 증가에 따른 지표 변화 | `shard_comparison.sql` | Table + 그룹 막대(선택) | 샤드 증가 시 conflicts 감소, 단 shard_misses 및 p95 증가라는 트레이드오프를 단일 표로 제시한다 |
| P10 | 차감 경로별 경합 | 차감 경로(single/split/replan)별 비용 | `contention.sql` | Bar (path별) | `avg_attempts` 및 `conflicts`가 높은 경로가 병목 지점이다 |

> P9는 복수 회차(shard1/4/8)를 횡으로 비교하므로 `$run_id` 변수에 종속시키지 않고 고정 집합을 대상으로 한다. 이 고정 집합은 `shard_comparison.sql`의 `run_id IN (...)` 필터를 분석할 회차 ID로 활성화(주석 해제)해야 적용되며, 비워 두면 같은 날 다른 stock_deduct 회차가 섞인다.

### ⑤ 보안 및 인프라
| ID | 패널 | 측정 목적 | 쿼리 | 시각화 | 해석 |
|---|---|---|---|---|---|
| P11 | WAF 룰별 차단 | 레이트 룰의 실제 차단 여부 | `waf_block.sql` | Bar / Table | 룰별 `hits` 중 레이트 룰 행(`terminatingruleid` = 레이트 규칙 이름)만 본다. 매니지드 룰 차단은 k6 예외와 무관하게 잡힐 수 있어 구분이 필요하다. k6 예외(`waf_exempt_k6`)를 해제한 시나리오에서 레이트 룰 행의 `hits` 증가를 차단 효과로 해석한다 |
| P12 | ALB 오류·지연 | 장애 원인(인프라 대 애플리케이션) 구분 | `alb_errors.sql` | Time series | `elb_5xx_infra`(`target_status_code='-'` AND `elb_status_code>=500` — 타깃 미도달 ALB 자체 5xx) 증가는 인프라, `target_5xx`(`target_status_code`가 5로 시작) 증가는 애플리케이션/ECS 5xx를 의미한다. `p95_target_sec`(초)를 애플리케이션 `latency_ms`(밀리초)와 단위를 환산해 대조한다 |

---

## 패널 ↔ 쿼리 커버리지 (7개 쿼리 전부 사용)
| 쿼리 | 사용 패널 |
|---|---|
| `run_summary.sql` | P1·P2·P3·P4 |
| `latency_timeline.sql` | P5·P6 |
| `soldout_integrity.sql` | P7·P8 |
| `shard_comparison.sql` | P9 |
| `contention.sql` | P10 |
| `waf_block.sql` | P11 |
| `alb_errors.sql` | P12 |

## 비용 메모
- Athena는 쿼리 실행 시 스캔 바이트 기준으로 과금되므로, 대시보드 자동 갱신 주기를 짧게 설정할 경우 반복 스캔 비용이 발생한다. 발표 및 분석 시에는 수동 갱신을 권장한다(Parquet 및 파티션 적용으로 스캔량은 이미 최소화됨).
- Managed Grafana는 워크스페이스 활성 기간 동안 사용자 단위로 과금된다(상시 운영 대 발표 전용 여부는 E2에서 결정). 본 명세는 측정 목적·쿼리·시각화·해석의 조합으로 도구 독립적으로 작성했으나, CloudWatch 대시보드는 Athena를 네이티브 데이터소스로 지원하지 않아(지원: OpenSearch/Prometheus/RDS/S3 CSV 등) 그대로는 구현되지 않는다 — CloudWatch로 구현하려면 Athena 쿼리를 실행하는 커스텀 Lambda 위젯이 필요하다. 기본은 Athena를 네이티브 지원하는 Managed Grafana(또는 QuickSight) 기준이다.

## 선행조건 / 다음 단계
0. (선행) 앱 지표 데이터 수집 — 현재 `envs/dev`는 `app_log_group_names = []`라 CloudWatch 구독이 생성되지 않아 `app_metrics`에 데이터가 쌓이지 않는다. 구독 배선이 완료되기 전까지 P1~P10은 비활성(데이터 없음)으로 둔다.
1. (선행) ALB·WAF 테이블 생성 — Terraform은 `app_metrics` 테이블만 만든다. P11·P12를 쓰려면 Athena에서 `athena/20_alb_logs.sql`·`athena/30_waf_logs.sql`을 `LOG_BUCKET`·`ACCOUNT_ID` 치환 후 실행한다.
2. 시각화 도구를 확정한다. 아래 Athena 연결·변수 단계는 Athena를 네이티브 데이터소스로 지원하는 Managed Grafana(또는 QuickSight) 기준이다. CloudWatch 대시보드는 Athena 네이티브 연결을 지원하지 않으므로, 선택 시 Athena 쿼리를 실행하는 커스텀 Lambda 위젯이 별도로 필요하다.
3. (Grafana/QuickSight) Athena 데이터소스를 연결하고 `$run_id`·`$date` 변수를 생성한다. CloudWatch를 쓰면 이 단계 대신 커스텀 Lambda 위젯으로 쿼리를 실행하고 값을 파라미터화한다.
4. P1~P12를 섹션 순서에 따라 배치하고 각 패널에 대응 쿼리를 연결한다.
