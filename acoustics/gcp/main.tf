data "google_compute_image" "ubuntu_2404" {
  family  = "ubuntu-2404-lts-amd64"
  project = "ubuntu-os-cloud"
}

resource "google_compute_firewall" "app_ingress" {
  name    = "${var.project_name}-allow-ssh-and-app"
  network = "default"

  allow {
    protocol = "tcp"
    ports    = ["22", "8000"]
  }

  source_ranges = [var.allowed_ssh_cidr]
  target_tags   = ["${var.project_name}-app", "${var.project_name}-state"]
}

resource "google_compute_firewall" "state_nfs_ingress" {
  name    = "${var.project_name}-allow-nfs-from-app"
  network = "default"

  allow {
    protocol = "tcp"
    ports    = ["2049"]
  }

  source_tags = ["${var.project_name}-app"]
  target_tags = ["${var.project_name}-state"]
}

resource "google_compute_instance" "app" {
  count        = 2
  name         = "${var.project_name}-app-${count.index + 1}"
  machine_type = var.machine_type
  zone         = count.index == 0 ? var.gcp_zone : var.secondary_zone
  tags         = ["${var.project_name}-app"]

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_2404.self_link
      size  = 20
      type  = "pd-balanced"
    }
  }

  network_interface {
    network = "default"
    access_config {}
  }

  metadata = {
    ssh-keys = "ubuntu:${var.ssh_public_key}"
  }

  labels = {
    project = var.project_name
    role    = "app"
  }
}

resource "google_compute_instance" "state" {
  name         = "${var.project_name}-state-1"
  machine_type = var.machine_type
  zone         = var.gcp_zone
  tags         = ["${var.project_name}-state"]

  boot_disk {
    initialize_params {
      image = data.google_compute_image.ubuntu_2404.self_link
      size  = 30
      type  = "pd-balanced"
    }
  }

  network_interface {
    network = "default"
    access_config {}
  }

  metadata = {
    ssh-keys = "ubuntu:${var.ssh_public_key}"
  }

  labels = {
    project = var.project_name
    role    = "state"
  }
}
