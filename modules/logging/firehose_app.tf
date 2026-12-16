# 앱 재고 지표 Firehose: CloudWatch Logs → S3 (JSON → Parquet 변환)

data "aws_iam_policy_document" "firehose_app_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["firehose.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "firehose_app" {
  name               = "${var.name}-fh-app"
  assume_role_policy = data.aws_iam_policy_document.firehose_app_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "firehose_app" {
  statement {
    sid = "S3Write"
    actions = [
      "s3:AbortMultipartUpload",
      "s3:GetBucketLocation",
      "s3:GetObject",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:PutObject",
    ]
    resources = [aws_s3_bucket.lake.arn, "${aws_s3_bucket.lake.arn}/*"]
  }

  # Parquet 변환 시 테이블 스키마를 읽어야 함
  statement {
    sid     = "GlueReadSchema"
    actions = ["glue:GetTable", "glue:GetTableVersion", "glue:GetTableVersions"]
    resources = [
      "arn:aws:glue:${local.region}:${local.account_id}:catalog",
      "arn:aws:glue:${local.region}:${local.account_id}:database/${aws_glue_catalog_database.logs.name}",
      "arn:aws:glue:${local.region}:${local.account_id}:table/${aws_glue_catalog_database.logs.name}/${aws_glue_catalog_table.app_metrics.name}",
    ]
  }
}

resource "aws_iam_role_policy" "firehose_app" {
  name   = "${var.name}-fh-app"
  role   = aws_iam_role.firehose_app.id
  policy = data.aws_iam_policy_document.firehose_app.json
}

resource "aws_kinesis_firehose_delivery_stream" "app" {
  name        = "${var.name}-app-metrics"
  destination = "extended_s3"

  extended_s3_configuration {
    role_arn            = aws_iam_role.firehose_app.arn
    bucket_arn          = aws_s3_bucket.lake.arn
    prefix              = "app/dt=!{timestamp:yyyy-MM-dd}/"
    error_output_prefix = "app-errors/result=!{firehose:error-output-type}/dt=!{timestamp:yyyy-MM-dd}/"
    buffering_size      = var.firehose_buffer_size_mb
    buffering_interval  = var.firehose_buffer_interval
    # Parquet 변환이 켜지면 압축은 끔 (Parquet 자체 SNAPPY 압축)
    compression_format = "UNCOMPRESSED"

    data_format_conversion_configuration {
      input_format_configuration {
        deserializer {
          open_x_json_ser_de {}
        }
      }
      output_format_configuration {
        serializer {
          parquet_ser_de {}
        }
      }
      schema_configuration {
        role_arn      = aws_iam_role.firehose_app.arn
        database_name = aws_glue_catalog_database.logs.name
        table_name    = aws_glue_catalog_table.app_metrics.name
        region        = local.region
      }
    }
  }

  tags = var.tags
}
