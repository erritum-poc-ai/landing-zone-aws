output "managed_zone_keys" {
  description = "Public-safe keys of Cloudflare zones managed by this platform workspace."
  value       = sort(keys(var.managed_zones))
}

output "shared_dns_record_ids" {
  description = "Map of shared platform DNS record keys to Cloudflare record IDs."
  value       = { for k, r in cloudflare_dns_record.shared : k => r.id }
}
