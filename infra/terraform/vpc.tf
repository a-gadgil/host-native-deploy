resource "google_compute_network" "qc_vpc" {
  name                    = "qc-vpc"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "qc_subnet" {
  name          = "qc-subnet-mumbai"
  ip_cidr_range = "10.20.0.0/24"
  region        = var.region
  network       = google_compute_network.qc_vpc.id
}

# Cloud NAT allows private VMs (app & data nodes) to reach Debian apt mirrors without public IPs
resource "google_compute_router" "qc_router" {
  name    = "qc-nat-router"
  region  = var.region
  network = google_compute_network.qc_vpc.id
}

resource "google_compute_router_nat" "qc_nat" {
  name                               = "qc-cloud-nat"
  router                             = google_compute_router.qc_router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "ALL_SUBNETWORKS_ALL_IP_RANGES"
}

# Rule 1: Allow HTTP (:80) from internet ONLY to edge proxy VMs
resource "google_compute_firewall" "allow_edge_http" {
  name    = "qc-allow-edge-http"
  network = google_compute_network.qc_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["qc-edge"]
}

# Rule 2: Allow internal service mesh traffic strictly inside 10.20.0.0/24
resource "google_compute_firewall" "allow_internal_mesh" {
  name    = "qc-allow-internal-mesh"
  network = google_compute_network.qc_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["8091-8095", "6379", "5432"]
  }

  source_ranges = ["10.20.0.0/24"]
}

# Rule 3: Allow SSH via GCP Identity-Aware Proxy (IAP) tunnel (zero public port 22 exposure)
resource "google_compute_firewall" "allow_iap_ssh" {
  name    = "qc-allow-iap-ssh"
  network = google_compute_network.qc_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = ["35.235.240.0/20"]
}
