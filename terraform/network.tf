resource "google_compute_network" "tier_vpc" {
  name                    = "three-tier-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "tier_subnet" {
  name          = "three-tier-subnet"
  ip_cidr_range = "10.10.0.0/24"
  region        = var.region
  network       = google_compute_network.tier_vpc.id
}

# Static external IP reserved for the Caddy edge + stateless compute Spot VM
resource "google_compute_address" "edge_static_ip" {
  name   = "three-tier-edge-ip"
  region = var.region
}

# Allow HTTP/HTTPS to the stateless edge node
resource "google_compute_firewall" "allow_edge_web" {
  name    = "allow-3tier-edge-web"
  network = google_compute_network.tier_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["edge-compute"]
}

# Allow SSH for Ansible orchestration
resource "google_compute_firewall" "allow_ansible_ssh" {
  name    = "allow-3tier-ansible-ssh"
  network = google_compute_network.tier_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["ansible-managed"]
}

# Allow internal VPC traffic from stateless compute to stateful data tier (MariaDB 3306, Redis 6379)
resource "google_compute_firewall" "allow_internal_data" {
  name    = "allow-3tier-internal-data"
  network = google_compute_network.tier_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["3306", "6379"]
  }

  source_tags = ["edge-compute"]
  target_tags = ["stateful-data"]
}
