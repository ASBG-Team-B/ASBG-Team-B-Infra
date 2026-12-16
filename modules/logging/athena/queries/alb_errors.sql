-- ALB 레벨 오류/지연 타임라인 (인프라 장애 vs 앱 처리 구분)
SELECT
  date_trunc('minute', from_iso8601_timestamp(time)) AS minute,
  count(*)                                       AS requests,
  count_if(elb_status_code >= 500)               AS elb_5xx,
  count_if(target_status_code = '503')           AS target_503,
  approx_percentile(target_processing_time, 0.95) AS p95_target_sec
FROM ticketing_logs.alb_logs
WHERE dt = date_format(current_date, '%Y/%m/%d')
GROUP BY 1
ORDER BY 1;
