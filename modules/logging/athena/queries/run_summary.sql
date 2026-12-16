-- 회차(run_id)·서비스별 처리량 / 지연 / 경합 요약
-- 프로젝트 목표3: "어디가 병목이고 무엇이 효과였는지 수치로 설명"
SELECT
  run_id, service,
  count(*)                                         AS ops,
  count_if(result = 'CONFIRMED')                   AS confirmed,
  count_if(result = 'SOLD_OUT')                    AS sold_out,
  count_if(result = 'RETRYABLE')                   AS retryable,
  count_if(result = 'ALREADY_PROCESSED')           AS already_processed,
  count_if(result NOT IN
    ('CONFIRMED','SOLD_OUT','RETRYABLE','ALREADY_PROCESSED')) AS others,
  approx_percentile(latency_ms, 0.50)              AS p50_ms,
  approx_percentile(latency_ms, 0.95)              AS p95_ms,
  approx_percentile(latency_ms, 0.99)              AS p99_ms,
  sum(retries)                                     AS retries,
  sum(conflicts)                                   AS conflicts,
  min(ts)                                          AS first_ts,
  max(ts)                                          AS last_ts
FROM ticketing_logs.app_metrics
WHERE dt = date_format(current_date, '%Y-%m-%d')
  AND run_id <> 'none'
GROUP BY run_id, service
ORDER BY run_id, service;
