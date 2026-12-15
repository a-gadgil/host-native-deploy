variable "gcp_project_id" {
  description = "Google Cloud Project ID for Acoustics Compute Engine VMs"
  type        = string
}

variable "gcp_region" {
  description = "GCP region for the Acoustics 3-node fleet"
  type        = string
  default     = "asia-south1"
}

variable "gcp_zone" {
  description = "Default GCP zone for the Acoustics fleet"
  type        = string
  default     = "asia-south1-a"
}

variable "secondary_zone" {
  description = "Secondary GCP zone for spreading app nodes across zones"
  type        = string
  default     = "asia-south1-b"
}

variable "project_name" {
  description = "Name prefix for Acoustics GCP resources"
  type        = string
  default     = "acoustics"
}

variable "machine_type" {
  description = "Compute Engine machine type for app and state VMs"
  type        = string
  default     = "e2-small"
}

variable "allowed_ssh_cidr" {
  description = "CIDR block allowed to SSH and reach port 8000 (restrict to your IP/32)"
  type        = string
}

variable "ssh_public_key" {
  description = "SSH public key line for user ubuntu (e.g. contents of ~/.ssh/id_ed25519.pub)"
  type        = string
}
