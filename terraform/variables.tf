variable "aws_region" {
  description = "AWS region to deploy the DevSecOps lab infrastructure"
  type        = string
  default     = "us-east-1"
}

variable "my_ip_cidr" {
  description = "Your public IPv4 CIDR block (e.g., 203.0.113.25/32) for inbound access"
  type        = string
}

variable "key_name" {
  description = "Existing EC2 Key Pair name in AWS"
  type        = string
  default     = "devops-key"
}
