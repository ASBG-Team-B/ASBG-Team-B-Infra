-- 병목 설명용: 재고 차감 경로(single/split/replan)별 경합 지표
-- {{RUN_ID}} 를 분석할 k6 실행 회차로 바꿔서 실행
SELECT
  path,
  count(*)              AS ops,
  sum(conflicts)        AS conflicts,
  sum(shard_misses)     AS shard_misses,
  sum(snapshot_reads)   AS snapshot_reads,
  avg(attempts * 1.0)   AS avg_attempts,
  max(attempts)         AS max_attempts
FROM ticketing_logs.app_metrics
WHERE dt = date_format(current_date, '%Y-%m-%d')
  AND run_id = '{{RUN_ID}}'
  AND metric = 'stock_deduct'
GROUP BY path
ORDER BY ops DESC;
