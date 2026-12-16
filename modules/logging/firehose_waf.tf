############################################
# WAF 로그 Firehose: WAF → S3 (JSON gzip)
#  ⚠️ 스트림 이름은 반드시 aws-waf-logs- 로 시작해야 WAF 가 붙음
############################################

data "aws_iam_policy_document" "firehose_waf_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["firehose.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "firehose_waf" {
  name               = "${var.name}-fh-waf"
  assume_role_policy = data.aws_iam_policy_document.firehose_waf_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "firehose_waf" {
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
}

resource "aws_iam_role_policy" "firehose_waf" {
  name   = "${var.name}-fh-waf"
  role   = aws_iam_role.firehose_waf.id
  policy = data.aws_iam_policy_document.firehose_waf.json
}

resource "aws_kinesis_firehose_delivery_stream" "waf" {
  name        = "aws-waf-logs-${var.name}"
  destination = "extended_s3"

  extended_s3_configuration {
    role_arn            = aws_iam_role.firehose_waf.arn
    bucket_arn          = aws_s3_bucket.lake.arn
    prefix              = "waf/dt=!{timestamp:yyyy-MM-dd}/"
    error_output_prefix = "waf-errors/result=!{firehose:error-output-type}/dt=!{timestamp:yyyy-MM-dd}/"
    buffering_size      = 5
    buffering_interval  = var.firehose_buffer_interval
    compression_format  = "GZIP"
  }

  tags = var.tags
}
