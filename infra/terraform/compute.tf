locals {
  common_metadata = {
    ssh-keys = "${var.ssh_user}:${file(pathexpand(var.ssh_pub_key_path))}"
  }
}

resource "google_compute_instance" "qc_edge" {
  name         = "qc-edge-01"
  machine_type = "e2-micro"
  zone         = var.zone
  tags         = ["qc-edge"]

  boot_disk {
    initialize_params {
      image = var.os_image
      size  = 10
      type  = "pd-standard"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.qc_subnet.id
    network_ip = "10.20.0.10"
    access_config {} # Ephemeral public IP for Nginx edge ingress
  }

  scheduling {
    preemptible                 = true
    automatic_restart           = false
    provisioning_model          = "SPOT"
    instance_termination_action = "STOP"
  }

  metadata = local.common_metadata
}

resource "google_compute_instance" "qc_app" {
  name         = "qc-app-01"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["qc-app"]

  boot_disk {
    initialize_params {
      image = var.os_image
      size  = 15
      type  = "pd-standard"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.qc_subnet.id
    network_ip = "10.20.0.20"
  }

  scheduling {
    preemptible                 = true
    automatic_restart           = false
    provisioning_model          = "SPOT"
    instance_termination_action = "STOP"
  }

  metadata = local.common_metadata
}

resource "google_compute_instance" "qc_data" {
  name         = "qc-data-01"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["qc-data"]

  boot_disk {
    initialize_params {
      image = var.os_image
      size  = 20
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.qc_subnet.id
    network_ip = "10.20.0.30"
  }

  scheduling {
    preemptible                 = true
    automatic_restart           = false
    provisioning_model          = "SPOT"
    instance_termination_action = "STOP"
  }

  metadata = local.common_metadata
}
