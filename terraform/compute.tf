# Stateless Edge & Compute Tier (Caddy + Go API + Rust Worker) on a GCP Spot VM
resource "google_compute_instance" "spot_compute" {
  name         = "three-tier-spot-compute"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["edge-compute", "ansible-managed"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 15
      type  = "pd-balanced"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.tier_subnet.id
    access_config {
      nat_ip = google_compute_address.edge_static_ip.address
    }
  }

  scheduling {
    provisioning_model          = "SPOT"
    instance_termination_action = "STOP"
    preemptible                 = true
    automatic_restart           = false
  }

  metadata = {
    ssh-keys = "${var.ssh_user}:${file(pathexpand(var.ssh_pub_key_path))}"
  }
}

# Dedicated persistent disk for MariaDB & Redis state across Spot preemptions
resource "google_compute_disk" "stateful_data_disk" {
  name = "three-tier-data-disk"
  type = "pd-balanced"
  zone = var.zone
  size = 20
}

# Stateful Data Tier (MariaDB + Redis) on a GCP Spot VM with fixed internal VPC IP
resource "google_compute_instance" "stateful_data" {
  name         = "three-tier-spot-data"
  machine_type = "e2-small"
  zone         = var.zone
  tags         = ["stateful-data", "ansible-managed"]

  boot_disk {
    initialize_params {
      image = "debian-cloud/debian-12"
      size  = 15
      type  = "pd-balanced"
    }
  }

  attached_disk {
    source      = google_compute_disk.stateful_data_disk.id
    device_name = "tier-data"
    mode        = "READ_WRITE"
  }

  network_interface {
    subnetwork = google_compute_subnetwork.tier_subnet.id
    network_ip = "10.10.0.10"
    access_config {} # Ephemeral IP solely for Ansible SSH & apt package installation
  }

  scheduling {
    provisioning_model          = "SPOT"
    instance_termination_action = "STOP"
    preemptible                 = true
    automatic_restart           = false
  }

  metadata = {
    ssh-keys = "${var.ssh_user}:${file(pathexpand(var.ssh_pub_key_path))}"
  }
}

output "ansible_targets" {
  description = "Target IPs for Ansible inventory"
  value = {
    spot_compute_public_ip  = google_compute_address.edge_static_ip.address
    stateful_data_public_ip = google_compute_instance.stateful_data.network_interface[0].access_config[0].nat_ip
    stateful_data_vpc_ip    = google_compute_instance.stateful_data.network_interface[0].network_ip
  }
}
