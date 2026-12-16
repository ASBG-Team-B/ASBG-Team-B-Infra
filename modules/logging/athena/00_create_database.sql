-- 로그/분석 파트: Glue 카탈로그 데이터베이스
-- Athena 콘솔에서 실행 (인프라 apply 전에도 동작 확인 가능)
CREATE DATABASE IF NOT EXISTS ticketing_logs
COMMENT 'ASBG Team B - 티켓팅 로그 레이크 (ALB / WAF / 앱 지표)';
