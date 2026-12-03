# terraform output 으로 팀에 공유할 값

output "vpc_id" {
  value = module.network.vpc_id
}

output "private_subnet_ids" {
  value = module.network.private_subnet_ids
}

output "public_subnet_ids" {
  value = module.network.public_subnet_ids
}

output "target_group_arn" {
  value = module.entry.target_group_arn
}

output "ecs_api_sg_id" {
  value = module.entry.ecs_api_sg_id
}

output "alb_request_count_resource_label" {
  value = module.entry.alb_request_count_resource_label
}

output "api_url" {
  value = module.entry.api_url
}

output "k6_instance_id" {
  value = module.entry.k6_instance_id
}

output "k6_private_ip" {
  value = module.entry.k6_private_ip
}

output "k6_eip" {
  value = module.entry.k6_eip
}

output "private_zone_id" {
  value = module.entry.private_zone_id
}
