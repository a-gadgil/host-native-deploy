variable "aws_region" {
  description = "AWS region for the Acoustics Spot EC2 fleet"
  type        = string
  default     = "ap-south-1"
}

variable "project_name" {
  description = "Name prefix for Acoustics resources"
  type        = string
  default     = "acoustics"
}

variable "instance_type" {
  description = "EC2 instance type for app and state Spot instances"
  type        = string
  default     = "t3.small"
}

variable "key_name" {
  description = "Existing AWS EC2 Key Pair name for SSH access"
  type        = string
}

variable "allowed_ssh_cidr" {
  description = "CIDR block allowed to SSH into the EC2 instances (restrict to your IP/32)"
  type        = string
}

variable "spot_max_price" {
  description = "Optional maximum hourly Spot price in USD (leave empty for on-demand cap)"
  type        = string
  default     = ""
}

variable "availability_zones" {
  description = "Explicit availability zones for public subnets (avoids DescribeAvailabilityZones)"
  type        = list(string)
  default     = ["ap-south-1a", "ap-south-1b"]
}

variable "ami_id" {
  description = "Explicit Ubuntu 24.04 AMI ID for the target region (avoids DescribeImages)"
  type        = string
}
