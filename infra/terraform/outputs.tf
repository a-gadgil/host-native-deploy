output "edge_public_ip" {
  description = "Public IP of Nginx Edge Proxy (qc-edge-01)"
  value       = google_compute_instance.qc_edge.network_interface[0].access_config[0].nat_ip
}

output "private_ips" {
  description = "Static internal RFC1918 IPs inside qc-subnet-mumbai"
  value = {
    edge = google_compute_instance.qc_edge.network_interface[0].network_ip
    app  = google_compute_instance.qc_app.network_interface[0].network_ip
    data = google_compute_instance.qc_data.network_interface[0].network_ip
  }
}
