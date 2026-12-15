resource "aws_default_vpc" "default" {
  tags = {
    Name    = "${var.project_name}-default-vpc"
    Project = var.project_name
  }
}

resource "aws_default_subnet" "default_a" {
  availability_zone = var.availability_zones[0]

  tags = {
    Name    = "${var.project_name}-default-subnet-a"
    Project = var.project_name
  }
}

resource "aws_default_subnet" "default_b" {
  availability_zone = var.availability_zones[1]

  tags = {
    Name    = "${var.project_name}-default-subnet-b"
    Project = var.project_name
  }
}

resource "aws_security_group" "app_sg" {
  name        = "${var.project_name}-app-sg"
  description = "Security group for Acoustics streaming app Spot instances"
  vpc_id      = aws_default_vpc.default.id

  ingress {
    description = "SSH from allowed CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  ingress {
    description = "Acoustics API/streaming port"
    from_port   = 8000
    to_port     = 8000
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  egress {
    description = "Allow outbound traffic for OS/Python packages and internal state"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.project_name}-app-sg"
    Project = var.project_name
  }
}

resource "aws_security_group" "state_sg" {
  name        = "${var.project_name}-state-sg"
  description = "Security group for isolated Acoustics state Spot instance"
  vpc_id      = aws_default_vpc.default.id

  ingress {
    description = "SSH from allowed CIDR"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]
  }

  ingress {
    description     = "State store access from app security group (NFS/state port)"
    from_port       = 2049
    to_port         = 2049
    protocol        = "tcp"
    security_groups = [aws_security_group.app_sg.id]
  }

  egress {
    description = "Allow outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "${var.project_name}-state-sg"
    Project = var.project_name
  }
}

resource "aws_instance" "app" {
  count         = 2
  ami           = var.ami_id
  instance_type = var.instance_type
  subnet_id     = count.index == 0 ? aws_default_subnet.default_a.id : aws_default_subnet.default_b.id
  key_name      = var.key_name

  vpc_security_group_ids = [aws_security_group.app_sg.id]

  instance_market_options {
    market_type = "spot"
    spot_options {
      instance_interruption_behavior = "terminate"
      spot_instance_type             = "one-time"
      max_price                      = var.spot_max_price != "" ? var.spot_max_price : null
    }
  }

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
  }

  tags = {
    Name    = "${var.project_name}-app-${count.index + 1}"
    Role    = "app"
    Project = var.project_name
  }
}

resource "aws_instance" "state" {
  ami           = var.ami_id
  instance_type = var.instance_type
  subnet_id     = aws_default_subnet.default_a.id
  key_name      = var.key_name

  vpc_security_group_ids = [aws_security_group.state_sg.id]

  instance_market_options {
    market_type = "spot"
    spot_options {
      instance_interruption_behavior = "terminate"
      spot_instance_type             = "one-time"
      max_price                      = var.spot_max_price != "" ? var.spot_max_price : null
    }
  }

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }

  tags = {
    Name    = "${var.project_name}-state-1"
    Role    = "state"
    Project = var.project_name
  }
}
