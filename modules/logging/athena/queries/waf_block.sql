-- WAF 레이트 룰 차단 효과 (waf-block-test 시나리오, 429)
SELECT terminatingruleid, action, count(*) AS hits
FROM ticketing_logs.waf_logs
WHERE dt = date_format(current_date, '%Y-%m-%d')
  AND action = 'BLOCK'
GROUP BY terminatingruleid, action
ORDER BY hits DESC;
