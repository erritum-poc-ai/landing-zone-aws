# ==============================================================================
# Shared Cloudflare Platform Layer
# ==============================================================================
# Owns shared root zone security baselines (SSL/TLS Full Strict, min TLS 1.2,
# Always Use HTTPS, DNSSEC) and shared apex/email/CAA DNS records so multiple
# onboarded application repos (`stock-compare`, `abs-explorer`, etc.) can share
# a root domain cleanly without Terraform state conflicts.
#
# Application-specific subdomain CNAMEs and ACM validation records stay inside
# each application repo's own `infra/` workspace using a zone-scoped DNS-Edit
# token.

resource "cloudflare_zone_dnssec" "this" {
  for_each = { for k, v in var.managed_zones : k => v if v.enable_dnssec }

  zone_id = each.value.zone_id
  status  = "active"
}

resource "cloudflare_zone_setting" "ssl" {
  for_each = var.managed_zones

  zone_id    = each.value.zone_id
  setting_id = "ssl"
  value      = each.value.ssl_mode
}

resource "cloudflare_zone_setting" "min_tls_version" {
  for_each = var.managed_zones

  zone_id    = each.value.zone_id
  setting_id = "min_tls_version"
  value      = each.value.min_tls_version
}

resource "cloudflare_zone_setting" "always_use_https" {
  for_each = var.managed_zones

  zone_id    = each.value.zone_id
  setting_id = "always_use_https"
  value      = each.value.always_use_https ? "on" : "off"
}

resource "cloudflare_zone_setting" "automatic_https_rewrites" {
  for_each = var.managed_zones

  zone_id    = each.value.zone_id
  setting_id = "automatic_https_rewrites"
  value      = each.value.automatic_https ? "on" : "off"
}

resource "cloudflare_zone_setting" "tls_1_3" {
  for_each = var.managed_zones

  zone_id    = each.value.zone_id
  setting_id = "tls_1_3"
  value      = each.value.tls_1_3
}

resource "cloudflare_dns_record" "shared" {
  for_each = var.shared_dns_records

  zone_id  = var.managed_zones[each.value.zone_key].zone_id
  name     = each.value.name
  type     = upper(each.value.type)
  content  = each.value.content
  ttl      = each.value.ttl
  proxied  = each.value.proxied
  priority = each.value.priority
  comment  = each.value.comment

  lifecycle {
    precondition {
      condition     = contains(keys(var.managed_zones), each.value.zone_key)
      error_message = "Every shared_dns_records entry must reference a key defined in managed_zones."
    }
  }
}
