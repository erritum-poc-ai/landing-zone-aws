variable "managed_zones" {
  description = <<-EOT
    Optional map of shared Cloudflare root zones managed by the platform layer,
    keyed by a short public-safe slug (e.g. "primary"). Supply real zone IDs via
    private HCP workspace variables, never in public Git.
  EOT
  type = map(object({
    zone_id          = string
    enable_dnssec    = optional(bool, true)
    ssl_mode         = optional(string, "strict")
    min_tls_version  = optional(string, "1.2")
    always_use_https = optional(bool, true)
    automatic_https  = optional(bool, true)
    tls_1_3          = optional(string, "on")
  }))
  default = {}

  validation {
    condition = alltrue([
      for k, v in var.managed_zones :
      can(regex("^[a-z0-9][a-z0-9-]*$", k)) &&
      can(regex("^[0-9a-f]{32}$", v.zone_id)) &&
      contains(["strict", "full"], v.ssl_mode) &&
      contains(["1.2", "1.3"], v.min_tls_version) &&
      contains(["on", "off", "zrt"], v.tls_1_3)
    ])
    error_message = "Each managed zone must have a valid slug, 32-hex zone_id, ssl_mode (strict|full), min_tls_version (1.2|1.3), and tls_1_3 (on|off|zrt)."
  }
}

variable "shared_dns_records" {
  description = <<-EOT
    Optional map of shared platform-owned DNS records (e.g. apex CAA, SPF, DMARC,
    root verification records) keyed by a stable identifier. App-specific subdomain
    records belong in each application repo's own `infra/` workspace.
  EOT
  type = map(object({
    zone_key = string
    name     = string
    type     = string
    content  = string
    ttl      = optional(number, 300)
    proxied  = optional(bool, false)
    priority = optional(number, null)
    comment  = optional(string, "Managed by landing-zone-aws/terraform/cloudflare")
  }))
  default = {}

  validation {
    condition = alltrue([
      for _, r in var.shared_dns_records :
      contains(["A", "AAAA", "CNAME", "TXT", "MX", "CAA", "NS"], upper(r.type)) &&
      r.ttl >= 1
    ])
    error_message = "Each shared DNS record must use a supported record type and TTL >= 1."
  }
}
