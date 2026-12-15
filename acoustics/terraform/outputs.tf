output "app_public_ips" {
  description = "Public IP addresses of the Acoustics app Spot instances"
  value       = aws_instance.app[*].public_ip
}

output "app_private_ips" {
  description = "Private IP addresses of the Acoustics app Spot instances"
  value       = aws_instance.app[*].private_ip
}

output "state_public_ip" {
  description = "Public IP address of the Acoustics state Spot instance"
  value       = aws_instance.state.public_ip
}

output "state_private_ip" {
  description = "Private IP address of the Acoustics state Spot instance"
  value       = aws_instance.state.private_ip
}

output "ansible_inventory" {
  description = "Ready-to-paste Ansible inventory for the Acoustics 3-node Spot fleet"
  value       = <<-EOT
    [acoustics_app]
    app-1 ansible_host=${aws_instance.app[0].public_ip} private_ip=${aws_instance.app[0].private_ip}
    app-2 ansible_host=${aws_instance.app[1].public_ip} private_ip=${aws_instance.app[1].private_ip}

    [acoustics_state]
    state-1 ansible_host=${aws_instance.state.public_ip} private_ip=${aws_instance.state.private_ip}
  EOT
}
