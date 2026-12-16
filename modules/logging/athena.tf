# Athena 워크그룹 + 명명 쿼리

resource "aws_athena_workgroup" "this" {
  name = "${var.name}-wg"

  configuration {
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true
    # 쿼리당 스캔 상한 — 실수로 큰 스캔이 돌아 비용이 튀는 것 방지
    bytes_scanned_cutoff_per_query = var.athena_bytes_scanned_cutoff

    result_configuration {
      output_location = "s3://${aws_s3_bucket.lake.bucket}/athena-results/"
    }
  }

  tags = var.tags
}

# athena/queries/*.sql 을 그대로 명명 쿼리로 등록 (파일을 수정하면 apply 로 반영)
resource "aws_athena_named_query" "q" {
  for_each  = fileset("${path.module}/athena/queries", "*.sql")
  name      = trimsuffix(each.value, ".sql")
  database  = aws_glue_catalog_database.logs.name
  workgroup = aws_athena_workgroup.this.name
  query     = file("${path.module}/athena/queries/${each.value}")
}
