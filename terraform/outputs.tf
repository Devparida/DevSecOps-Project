output "public_ips" {
  description = "Public IPv4 addresses for browser access and SSH"
  value       = { for k, v in aws_instance.devsecops_nodes : k => v.public_ip }
}

output "private_ips" {
  description = "Private IPv4 addresses for internal VPC service communication"
  value       = { for k, v in aws_instance.devsecops_nodes : k => v.private_ip }
}
