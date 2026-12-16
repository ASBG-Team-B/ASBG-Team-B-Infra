-- ALB 액세스 로그 테이블 (gzip 텍스트, S3 직행)
-- entry 모듈이 s3://${LOG_BUCKET}/alb/AWSLogs/${ACCOUNT_ID}/elasticloadbalancing/ap-northeast-2/YYYY/MM/DD/ 로 적재
-- ※ regex 끝의 (?: .*)? 는 AWS가 뒤에 덧붙이는 trailing 필드(conn_trace_id 등)를 허용하기 위함.
--   없으면 그런 행은 전체 매칭에 실패해 모든 컬럼이 NULL 로 반환됨(그룹 수는 33개 컬럼과 동일하게 유지).
CREATE EXTERNAL TABLE IF NOT EXISTS ticketing_logs.alb_logs (
  type string, time string, elb string,
  client_ip string, client_port int, target_ip string, target_port int,
  request_processing_time double, target_processing_time double, response_processing_time double,
  elb_status_code int, target_status_code string,
  received_bytes bigint, sent_bytes bigint,
  request_verb string, request_url string, request_proto string,
  user_agent string, ssl_cipher string, ssl_protocol string,
  target_group_arn string, trace_id string, domain_name string, chosen_cert_arn string,
  matched_rule_priority string, request_creation_time string, actions_executed string,
  redirect_url string, lambda_error_reason string, target_port_list string,
  target_status_code_list string, classification string, classification_reason string
)
PARTITIONED BY (dt string)
ROW FORMAT SERDE 'org.apache.hadoop.hive.serde2.RegexSerDe'
WITH SERDEPROPERTIES (
  'serialization.format' = '1',
  'input.regex' =
  '([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*):([0-9]*) ([^ ]*)[:-]([0-9]*) ([-.0-9]*) ([-.0-9]*) ([-.0-9]*) (|[-0-9]*) (-|[-0-9]*) ([-0-9]*) ([-0-9]*) \"([^ ]*) (.*) (- |[^ ]*)\" \"([^\"]*)\" ([A-Z0-9-_]+) ([A-Za-z0-9.-]*) ([^ ]*) \"([^\"]*)\" \"([^\"]*)\" \"([^\"]*)\" ([-.0-9]*) ([^ ]*) \"([^\"]*)\" \"([^\"]*)\" \"([^ ]*)\" \"([^\\s]+?)\" \"([^\\s]+)\" \"([^ ]*)\" \"([^ ]*)\"(?: .*)?'
)
LOCATION 's3://${LOG_BUCKET}/alb/AWSLogs/${ACCOUNT_ID}/elasticloadbalancing/ap-northeast-2/'
TBLPROPERTIES (
  'projection.enabled'        = 'true',
  'projection.dt.type'        = 'date',
  'projection.dt.format'      = 'yyyy/MM/dd',
  'projection.dt.range'       = '2026/12/01,NOW',
  'storage.location.template' = 's3://${LOG_BUCKET}/alb/AWSLogs/${ACCOUNT_ID}/elasticloadbalancing/ap-northeast-2/${dt}/'
);
