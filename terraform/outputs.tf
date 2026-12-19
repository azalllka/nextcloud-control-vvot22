output "vm_public_ip" {
  description = "Public IPv4 of the Nextcloud VM (use as Ansible inventory host)"
  value       = yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address
}

output "nextcloud_url" {
  description = "Nextcloud HTTP endpoint"
  value       = "http://${local.domain}/"
}
