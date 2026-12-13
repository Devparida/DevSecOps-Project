data "aws_vpc" "default" {
  default = true
}

data "aws_ami" "ubuntu_2404" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_security_group" "devops_sg" {
  name        = "devops-sg"
  description = "Least-privilege security group for DevSecOps CI/CD pipeline (kind + Jenkins + Tools + Monitoring)"
  vpc_id      = data.aws_vpc.default.id

  ingress {
    description = "SSH from My IP"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "Jenkins UI from My IP"
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "Nexus UI from My IP"
    from_port   = 8081
    to_port     = 8081
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "SonarQube UI from My IP"
    from_port   = 9000
    to_port     = 9000
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "Grafana UI from My IP"
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "Prometheus UI from My IP"
    from_port   = 9090
    to_port     = 9090
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "Blackbox Exporter from My IP"
    from_port   = 9115
    to_port     = 9115
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "Kubernetes NodePort Range (Boardgame App) from My IP"
    from_port   = 30000
    to_port     = 32767
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }

  ingress {
    description = "All internal traffic within devops-sg (K8s API 6443, Node Exporter 9100, Sonar/Nexus)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    self        = true
  }

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "devops-sg"
    Project = "DevSecOps-Pipeline"
  }
}

locals {
  servers = {
    jenkins = {
      instance_type = "t3.small"
      volume_size   = 30
    }
    tools = {
      instance_type = "t3.small"
      volume_size   = 30
    }
    k8s-host = {
      instance_type = "c7i-flex.large"
      volume_size   = 25
    }
    monitoring = {
      instance_type = "t3.micro"
      volume_size   = 20
    }
  }
}

resource "aws_instance" "devsecops_nodes" {
  for_each               = local.servers
  ami                    = data.aws_ami.ubuntu_2404.id
  instance_type          = each.value.instance_type
  key_name               = var.key_name
  vpc_security_group_ids = [aws_security_group.devops_sg.id]

  user_data = <<-EOF
              #!/bin/bash
              hostnamectl set-hostname ${each.key}
              EOF

  root_block_device {
    volume_size = each.value.volume_size
    volume_type = "gp3"
  }

  tags = {
    Name    = each.key
    Project = "DevSecOps-Pipeline"
  }
}
