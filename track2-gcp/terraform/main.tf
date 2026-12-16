terraform {
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 5.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

variable "project_id" {
  type    = string
  default = "host-native-deploy"
}

variable "region" {
  type    = string
  default = "asia-south1"
}

variable "zone" {
  type    = string
  default = "asia-south1-a"
}

# Isolated VPC
resource "google_compute_network" "payapp_vpc" {
  name                    = "payapp-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "payapp_subnet" {
  name          = "payapp-subnet"
  ip_cidr_range = "10.20.0.0/24"
  region        = var.region
  network       = google_compute_network.payapp_vpc.id
}

# Edge firewall: allow HTTP only to app/edge VM
resource "google_compute_firewall" "allow_http_edge" {
  name    = "payapp-allow-http"
  network = google_compute_network.payapp_vpc.name
  allow {
    protocol = "tcp"
    ports    = ["80", "8088"]
  }
  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["payapp-edge"]
}

# Internal firewall: allow Postgres (5432) & Redis (6379) ONLY from app/worker VMs
resource "google_compute_firewall" "allow_internal_state" {
  name    = "payapp-allow-internal-state"
  network = google_compute_network.payapp_vpc.name
  allow {
    protocol = "tcp"
    ports    = ["5432", "6379"]
  }
  source_tags = ["payapp-edge"]
  target_tags = ["payapp-state"]
}

# Stateful VM (PostgreSQL + Redis) — Spot instance
resource "google_compute_instance" "state_vm" {
  name         = "payapp-state-01"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["payapp-state"]

  scheduling {
    provisioning_model          = "SPOT"
    instance_termination_action = "STOP"
    preemptible                 = true
    automatic_restart           = false
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 20
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.payapp_subnet.id
    # No external IP — internal only
  }
}

# Stateless Compute VM (Nginx + FastAPI + Settlement Worker) — Spot instance
resource "google_compute_instance" "edge_app_vm" {
  name         = "payapp-edge-01"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["payapp-edge"]

  scheduling {
    provisioning_model          = "SPOT"
    instance_termination_action = "DELETE"
    preemptible                 = true
    automatic_restart           = false
  }

  boot_disk {
    initialize_params {
      image = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
      size  = 15
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.payapp_subnet.id
    access_config {} # Ephemeral public IP for ingress
  }
}

output "state_internal_ip" {
  value = google_compute_instance.state_vm.network_interface[0].network_ip
}

output "edge_external_ip" {
  value = google_compute_instance.edge_app_vm.network_interface[0].access_config[0].nat_ip
}
