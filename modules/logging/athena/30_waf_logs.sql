-- WAF 로그 테이블 (Firehose JSON)
-- 흐름: WAF → Firehose(aws-waf-logs-*) → s3://${LOG_BUCKET}/waf/dt=YYYY-MM-DD/
CREATE EXTERNAL TABLE IF NOT EXISTS ticketing_logs.waf_logs (
  `timestamp`       bigint,
  action            string,            -- ALLOW | BLOCK | COUNT
  terminatingruleid string,            -- 레이트 룰이면 rate-limit 규칙 이름
  httprequest struct<
    clientip:   string,
    uri:        string,
    httpmethod: string
  >
)
PARTITIONED BY (dt string)
ROW FORMAT SERDE 'org.openx.data.jsonserde.JsonSerDe'
WITH SERDEPROPERTIES ('case.insensitive' = 'true')
LOCATION 's3://${LOG_BUCKET}/waf/'
TBLPROPERTIES (
  'projection.enabled'          = 'true',
  'projection.dt.type'          = 'date',
  'projection.dt.format'        = 'yyyy-MM-dd',
  'projection.dt.range'         = '2026-12-01,NOW',
  'projection.dt.interval'      = '1',
  'projection.dt.interval.unit' = 'DAYS',
  'storage.location.template'   = 's3://${LOG_BUCKET}/waf/dt=${dt}/'
);
