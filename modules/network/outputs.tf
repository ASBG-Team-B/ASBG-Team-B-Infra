output "vpc_id" {
  description = "VPC ID (모든 파트 공용)"
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  value = aws_vpc.this.cidr_block
}

output "public_subnet_ids" {
  description = "Public 서브넷 ID [2a, 2c]"
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "Private 서브넷 ID [2a, 2c] - ECS, ElastiCache, Lambda(VPC) 배치용"
  value       = aws_subnet.private[*].id
}

output "private_route_table_ids" {
  description = "Private 라우팅 테이블 ID (추가 Gateway 엔드포인트 연결용)"
  value       = aws_route_table.private[*].id
}
