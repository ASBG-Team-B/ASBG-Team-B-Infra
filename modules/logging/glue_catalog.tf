# Glue 카탈로그: 데이터베이스 + 앱 지표 테이블
#  - app_metrics 는 Athena 쿼리 대상이자 Firehose Parquet 변환 스키마로 재사용됨
#  - ALB / WAF 테이블은 RegexSerDe 정규식이 길어 athena/20_alb_logs.sql, 30_waf_logs.sql 로 관리

resource "aws_glue_catalog_database" "logs" {
  name        = var.glue_database_name
  description = "ASBG Team B - 티켓팅 로그 레이크"
}

resource "aws_glue_catalog_table" "app_metrics" {
  name          = "app_metrics"
  database_name = aws_glue_catalog_database.logs.name
  table_type    = "EXTERNAL_TABLE"

  parameters = {
    EXTERNAL                      = "TRUE"
    classification                = "parquet"
    "parquet.compression"         = "SNAPPY"
    "projection.enabled"          = "true"
    "projection.dt.type"          = "date"
    "projection.dt.format"        = "yyyy-MM-dd"
    "projection.dt.range"         = "2026-12-01,NOW"
    "projection.dt.interval"      = "1"
    "projection.dt.interval.unit" = "DAYS"
    # $${dt} 는 HCL 이 아니라 Athena 파티션 프로젝션이 채우는 값 (HCL 에선 $$ 로 이스케이프)
    "storage.location.template" = "s3://${aws_s3_bucket.lake.bucket}/app/dt=$${dt}/"
  }

  partition_keys {
    name = "dt"
    type = "string"
  }

  storage_descriptor {
    location      = "s3://${aws_s3_bucket.lake.bucket}/app/"
    input_format  = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetInputFormat"
    output_format = "org.apache.hadoop.hive.ql.io.parquet.MapredParquetOutputFormat"

    ser_de_info {
      serialization_library = "org.apache.hadoop.hive.ql.io.parquet.serde.ParquetHiveSerDe"
    }

    columns {
      name = "metric"
      type = "string"
    }
    columns {
      name = "ts"
      type = "string"
    }
    columns {
      name = "service"
      type = "string"
    }
    columns {
      name = "run_id"
      type = "string"
    }
    columns {
      name = "result"
      type = "string"
    }
    columns {
      name = "reason"
      type = "string"
    }
    columns {
      name = "ticket_item_id"
      type = "string"
    }
    columns {
      name = "quantity"
      type = "int"
    }
    columns {
      name = "shards"
      type = "int"
    }
    columns {
      name = "path"
      type = "string"
    }
    columns {
      name = "attempts"
      type = "int"
    }
    columns {
      name = "retries"
      type = "int"
    }
    columns {
      name = "conflicts"
      type = "int"
    }
    columns {
      name = "shard_misses"
      type = "int"
    }
    columns {
      name = "snapshot_reads"
      type = "int"
    }
    columns {
      name = "latency_ms"
      type = "bigint"
    }
    columns {
      name = "reservation_id"
      type = "string"
    }
    columns {
      name = "request_id"
      type = "string"
    }
  }
}
