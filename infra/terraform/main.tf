terraform {
  required_version = ">= 1.5.0"
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

variable "project_id" {
  type    = string
  default = "urban-host-lab"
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

# 1. Custom VPC & Subnet
resource "google_compute_network" "urban_vpc" {
  name                    = "urban-native-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "urban_subnet" {
  name          = "urban-native-subnet"
  ip_cidr_range = "10.20.0.0/24"
  region        = var.region
  network       = google_compute_network.urban_vpc.id
}

# 2. Firewall Rules (SSH + HTTP Edge)
resource "google_compute_firewall" "allow_ssh_http" {
  name    = "urban-allow-ssh-http"
  network = google_compute_network.urban_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22", "80"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["urban-edge"]
}

# 3. GCP Spot VM (Debian 12, Minimal Boot Disk, Zero Container Runtimes)
resource "google_compute_instance" "spot_node" {
  name         = "urban-spot-node-01"
  machine_type = "e2-micro"
  zone         = var.zone
  tags         = ["urban-edge"]

  scheduling {
    preemptible                 = true
    automatic_restart           = false
    provisioning_model          = "SPOT"
    instance_termination_action = "STOP"
  }

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 10
      type  = "pd-standard"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.urban_subnet.id
    access_config {} # Ephemeral external IP for SSH and HTTP
  }
}

output "spot_vm_external_ip" {
  value = google_compute_instance.spot_node.network_interface[0].access_config[0].nat_ip
}
