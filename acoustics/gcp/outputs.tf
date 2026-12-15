output "app_public_ips" {
  description = "External IP addresses of the Acoustics app Compute Engine VMs"
  value       = [for vm in google_compute_instance.app : vm.network_interface[0].access_config[0].nat_ip]
}

output "app_private_ips" {
  description = "Internal VPC IP addresses of the Acoustics app Compute Engine VMs"
  value       = [for vm in google_compute_instance.app : vm.network_interface[0].network_ip]
}

output "state_public_ip" {
  description = "External IP address of the Acoustics state Compute Engine VM"
  value       = google_compute_instance.state.network_interface[0].access_config[0].nat_ip
}

output "state_private_ip" {
  description = "Internal VPC IP address of the Acoustics state Compute Engine VM"
  value       = google_compute_instance.state.network_interface[0].network_ip
}

output "ansible_inventory" {
  description = "Inventory snippet for acoustics/ansible/inventory.ini"
  value       = <<-EOT
    [acoustics_app]
    app-1 ansible_host=${google_compute_instance.app[0].network_interface[0].access_config[0].nat_ip} private_ip=${google_compute_instance.app[0].network_interface[0].network_ip}
    app-2 ansible_host=${google_compute_instance.app[1].network_interface[0].access_config[0].nat_ip} private_ip=${google_compute_instance.app[1].network_interface[0].network_ip}

    [acoustics_state]
    state-1 ansible_host=${google_compute_instance.state.network_interface[0].access_config[0].nat_ip} private_ip=${google_compute_instance.state.network_interface[0].network_ip}

    [all:vars]
    ansible_user=ubuntu
    ansible_ssh_private_key_file=~/.ssh/id_ed25519
    ansible_python_interpreter=/usr/bin/python3
    acoustics_version=0.1.0
    acoustics_tarball_local=../../native-builds/app/dist/acoustics-0.1.0.tar.gz
  EOT
}
