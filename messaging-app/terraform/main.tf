terraform {
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

variable "project_id" {
  type        = string
  default     = "host-native-deploy"
}

variable "region" {
  type    = string
  default = "asia-south1"
}

variable "zone" {
  type    = string
  default = "asia-south1-a"
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

# VPC & Subnet
resource "google_compute_network" "msgd_vpc" {
  name                    = "msgd-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "msgd_subnet" {
  name          = "msgd-subnet"
  ip_cidr_range = "10.10.0.0/24"
  region        = var.region
  network       = google_compute_network.msgd_vpc.id
}

# Firewall: SSH to all VMs for Ansible
resource "google_compute_firewall" "msgd_ssh" {
  name    = "msgd-allow-ssh"
  network = google_compute_network.msgd_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["msgd-edge", "msgd-app", "msgd-state"]
}

# Firewall: HTTP only to Edge proxy
resource "google_compute_firewall" "msgd_http_edge" {
  name    = "msgd-allow-http-edge"
  network = google_compute_network.msgd_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["msgd-edge"]
}

# Firewall: Internal tier-to-tier traffic
resource "google_compute_firewall" "msgd_edge_to_app" {
  name    = "msgd-edge-to-app"
  network = google_compute_network.msgd_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["8080"]
  }

  source_tags = ["msgd-edge"]
  target_tags = ["msgd-app"]
}

resource "google_compute_firewall" "msgd_app_to_state" {
  name    = "msgd-app-to-state"
  network = google_compute_network.msgd_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["5432", "6379"]
  }

  source_tags = ["msgd-app"]
  target_tags = ["msgd-state"]
}

# VM 1: Edge Proxy (Nginx)
resource "google_compute_instance" "edge_node" {
  name         = "msgd-edge-01"
  machine_type = "e2-micro"
  zone         = var.zone
  tags         = ["msgd-edge"]

  scheduling {
    provisioning_model  = "SPOT"
    preemptible         = true
    automatic_restart   = false
    on_host_maintenance = "TERMINATE"
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 10
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.msgd_subnet.id
    access_config {}
  }
}

# VM 2: App Tier (Go msgd)
resource "google_compute_instance" "app_node" {
  name         = "msgd-app-01"
  machine_type = "e2-micro"
  zone         = var.zone
  tags         = ["msgd-app"]

  scheduling {
    provisioning_model  = "SPOT"
    preemptible         = true
    automatic_restart   = false
    on_host_maintenance = "TERMINATE"
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 15
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.msgd_subnet.id
    access_config {}
  }
}

# VM 3: State Tier (PostgreSQL + Redis)
resource "google_compute_instance" "state_node" {
  name         = "msgd-state-01"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["msgd-state"]

  scheduling {
    provisioning_model  = "SPOT"
    preemptible         = true
    automatic_restart   = false
    on_host_maintenance = "TERMINATE"
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.msgd_subnet.id
    access_config {}
  }
}

output "edge_public_ip" {
  value = google_compute_instance.edge_node.network_interface[0].access_config[0].nat_ip
}

output "app_public_ip" {
  value = google_compute_instance.app_node.network_interface[0].access_config[0].nat_ip
}

output "app_internal_ip" {
  value = google_compute_instance.app_node.network_interface[0].network_ip
}

output "state_public_ip" {
  value = google_compute_instance.state_node.network_interface[0].access_config[0].nat_ip
}

output "state_internal_ip" {
  value = google_compute_instance.state_node.network_interface[0].network_ip
}
