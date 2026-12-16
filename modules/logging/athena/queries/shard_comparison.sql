-- 샤드 수(shards)별 경합 vs 지연 트레이드오프 비교 (발표 핵심 쿼리)
-- 프로젝트 목표3: "무엇이 효과였는지 수치로 설명"
--
-- 같은 재고로 샤드 수만 바꿔 돌린 회차들을 한 줄씩 비교한다.
-- 해석: 샤드를 늘리면 conflicts(쓰기 경합)는 줄지만 shard_misses(빈 샤드 탐색)가
--   급증해 오히려 p95/p99 지연이 커진다 — 경합↓ 대신 탐색비용↑ 트레이드오프.
-- sold_out 이 회차마다 거의 동일하면 샤드 수와 무관하게 정확히 N장만 팔린 것(목표2).
--
-- 샤드 비교 회차만 보려면 아래 run_id IN (...) 을 쓰고, 전체를 보려면 주석 처리.
SELECT
  run_id,
  shards,
  count(*)                                AS deduct_ops,
  count_if(result = 'CONFIRMED')          AS confirmed,
  count_if(result = 'SOLD_OUT')           AS sold_out,
  sum(conflicts)                          AS conflicts,
  sum(shard_misses)                       AS shard_misses,
  count_if(path = 'replan')               AS replan_ops,
  sum(retries)                            AS retries,
  approx_percentile(latency_ms, 0.50)     AS p50_ms,
  approx_percentile(latency_ms, 0.95)     AS p95_ms,
  approx_percentile(latency_ms, 0.99)     AS p99_ms,
  max(latency_ms)                         AS max_ms
FROM ticketing_logs.app_metrics
WHERE dt = date_format(current_date, '%Y-%m-%d')
  AND metric = 'stock_deduct'
  AND run_id <> 'none'
  -- AND run_id IN ('r-main-shard1','r-main-shard4','r-main-shard8')
GROUP BY run_id, shards
ORDER BY shards, run_id;
