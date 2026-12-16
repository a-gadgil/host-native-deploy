variable "project_id" {
  description = "GCP project ID for dry-run and deployment"
  type        = string
  default     = "host-native-lab-project"
}

variable "region" {
  description = "GCP region"
  type        = string
  default     = "asia-south1"
}

variable "zone" {
  description = "GCP zone"
  type        = string
  default     = "asia-south1-a"
}

variable "ssh_user" {
  description = "SSH username provisioned on VMs for Ansible"
  type        = string
  default     = "adityamay24"
}

variable "ssh_pub_key_path" {
  description = "Path to local SSH public key"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}
