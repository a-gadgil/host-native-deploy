variable "project_id" {
  description = "GCP Project ID for host-native deployment labs"
  type        = string
}

variable "region" {
  description = "GCP Region"
  type        = string
  default     = "asia-south1"
}

variable "zone" {
  description = "GCP Zone"
  type        = string
  default     = "asia-south1-a"
}

variable "ssh_user" {
  description = "Linux username injected into VM metadata"
  type        = string
  default     = "aditya"
}

variable "ssh_pub_key_path" {
  description = "Path to local SSH public key"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "os_image" {
  description = "Debian 12 minimal image family"
  type        = string
  default     = "debian-cloud/debian-12"
}
