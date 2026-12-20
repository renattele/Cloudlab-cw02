output "vm_public_ip" {
  description = "Публичный IPv4-адрес виртуальной машины Nextcloud"
  value       = yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address
}

output "nextcloud_url" {
  description = "URL Nextcloud по доменному имени"
  value       = "http://${local.domain}/"
}

output "nextcloud_ip_url" {
  description = "URL Nextcloud по публичному IPv4-адресу"
  value       = "http://${yandex_compute_instance.nextcloud.network_interface[0].nat_ip_address}/"
}
