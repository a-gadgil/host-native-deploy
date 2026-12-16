terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

variable "region" {
  type    = string
  default = "ap-south-1" # Mumbai
}

provider "aws" {
  region = var.region
}

# Upload your existing local SSH public key
resource "aws_key_pair" "msgd_key" {
  key_name   = "msgd-deployer-key"
  public_key = file("~/.ssh/id_rsa.pub")
}

# Ubuntu 24.04 LTS amd64 AMI lookup
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

# VPC, Subnet & Internet Gateway
resource "aws_vpc" "msgd_vpc" {
  cidr_block           = "10.10.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "msgd-vpc" }
}

resource "aws_internet_gateway" "msgd_igw" {
  vpc_id = aws_vpc.msgd_vpc.id
  tags   = { Name = "msgd-igw" }
}

resource "aws_subnet" "msgd_subnet" {
  vpc_id                  = aws_vpc.msgd_vpc.id
  cidr_block              = "10.10.0.0/24"
  map_public_ip_on_launch = true
  tags                    = { Name = "msgd-subnet" }
}

resource "aws_route_table" "msgd_rt" {
  vpc_id = aws_vpc.msgd_vpc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.msgd_igw.id
  }
}

resource "aws_route_table_association" "msgd_rta" {
  subnet_id      = aws_subnet.msgd_subnet.id
  route_table_id = aws_route_table.msgd_rt.id
}

# Security Group 1: Edge (Public HTTP 80 + SSH 22)
resource "aws_security_group" "edge_sg" {
  name   = "msgd-edge-sg"
  vpc_id = aws_vpc.msgd_vpc.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Security Group 2: App (8080 only from Edge SG + SSH 22)
resource "aws_security_group" "app_sg" {
  name   = "msgd-app-sg"
  vpc_id = aws_vpc.msgd_vpc.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.edge_sg.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Security Group 3: State (5432 & 6379 only from App SG + SSH 22)
resource "aws_security_group" "state_sg" {
  name   = "msgd-state-sg"
  vpc_id = aws_vpc.msgd_vpc.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.app_sg.id]
  }
  ingress {
    from_port       = 6379
    to_port         = 6379
    protocol        = "tcp"
    security_groups = [aws_security_group.app_sg.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# VM 1: Edge Proxy (Nginx)
resource "aws_instance" "edge_node" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.msgd_subnet.id
  vpc_security_group_ids = [aws_security_group.edge_sg.id]
  key_name               = aws_key_pair.msgd_key.key_name
  tags                   = { Name = "msgd-edge-01" }
}

# VM 2: App Tier (Go msgd)
resource "aws_instance" "app_node" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.msgd_subnet.id
  vpc_security_group_ids = [aws_security_group.app_sg.id]
  key_name               = aws_key_pair.msgd_key.key_name
  tags                   = { Name = "msgd-app-01" }
}

# VM 3: State Tier (PostgreSQL + Redis - On-Demand)
resource "aws_instance" "state_node" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = "t3.small"
  subnet_id              = aws_subnet.msgd_subnet.id
  vpc_security_group_ids = [aws_security_group.state_sg.id]
  key_name               = aws_key_pair.msgd_key.key_name
  tags                   = { Name = "msgd-state-01" }
}

output "edge_public_ip" { value = aws_instance.edge_node.public_ip }
output "app_public_ip" { value = aws_instance.app_node.public_ip }
output "app_internal_ip" { value = aws_instance.app_node.private_ip }
output "state_public_ip" { value = aws_instance.state_node.public_ip }
output "state_internal_ip" { value = aws_instance.state_node.private_ip }
