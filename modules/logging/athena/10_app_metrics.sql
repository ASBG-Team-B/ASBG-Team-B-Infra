-- 앱 지표(stock.metrics) 테이블
-- 흐름: CloudWatch Logs(stock.metrics) → Firehose(Parquet 변환) → s3://${LOG_BUCKET}/app/dt=YYYY-MM-DD/
-- 필드 출처: StockMetrics.toJson() (api/worker 공통, snake_case, ts=UTC ms, null 값은 생략됨)
CREATE EXTERNAL TABLE IF NOT EXISTS ticketing_logs.app_metrics (
  metric          string,   -- stock_deduct | stock_restore
  ts              string,   -- 2026-12-10T05:00:00.123Z (UTC, ms 3자리)
  service         string,   -- api | worker
  run_id          string,   -- k6 실행 회차 (없으면 none)
  result          string,   -- CONFIRMED / SOLD_OUT / ...
  reason          string,   -- 복구 사유 (stock_restore 만)
  ticket_item_id  string,
  quantity        int,
  shards          int,
  path            string,   -- single | split | replan | none
  attempts        int,
  retries         int,      -- = attempts - 1
  conflicts       int,      -- TransactionConflict 횟수
  shard_misses    int,      -- stock_deduct 만
  snapshot_reads  int,      -- stock_deduct 만
  latency_ms      bigint,
  reservation_id  string,
  request_id      string
)
PARTITIONED BY (dt string)
STORED AS PARQUET
LOCATION 's3://${LOG_BUCKET}/app/'
TBLPROPERTIES (
  'projection.enabled'          = 'true',
  'projection.dt.type'          = 'date',
  'projection.dt.format'        = 'yyyy-MM-dd',
  'projection.dt.range'         = '2026-12-01,NOW',
  'projection.dt.interval'      = '1',
  'projection.dt.interval.unit' = 'DAYS',
  'storage.location.template'   = 's3://${LOG_BUCKET}/app/dt=${dt}/',
  'parquet.compression'         = 'SNAPPY'
);
