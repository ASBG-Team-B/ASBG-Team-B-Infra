-- 1분 버킷 처리량 + p95 지연 타임라인 (스케일링 효과 관찰)
-- {{RUN_ID}} 를 분석할 k6 실행 회차로 바꿔서 실행
SELECT
  date_trunc('minute', from_iso8601_timestamp(ts)) AS minute,
  count(*)                              AS ops,
  approx_percentile(latency_ms, 0.95)   AS p95_ms,
  sum(conflicts)                        AS conflicts
FROM ticketing_logs.app_metrics
WHERE dt = date_format(current_date, '%Y-%m-%d')
  AND run_id = '{{RUN_ID}}'
GROUP BY 1
ORDER BY 1;
