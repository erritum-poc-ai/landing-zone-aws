mock_provider "cloudflare" {
  override_during = plan
}

run "empty_defaults_create_zero_cloudflare_resources" {
  command = plan

  assert {
    condition     = length(cloudflare_zone_setting.ssl) == 0 && length(cloudflare_dns_record.shared) == 0
    error_message = "Default empty managed_zones must not create any Cloudflare resources."
  }
}

run "managed_zone_enforces_tls_baseline_and_shared_records" {
  command = plan

  variables {
    managed_zones = {
      primary = {
        zone_id = "0123456789abcdef0123456789abcdef"
      }
    }
    shared_dns_records = {
      dmarc = {
        zone_key = "primary"
        name     = "_dmarc.example.invalid"
        type     = "TXT"
        content  = "\"v=DMARC1; p=quarantine;\""
      }
    }
  }

  assert {
    condition     = cloudflare_zone_setting.ssl["primary"].value == "strict" && cloudflare_zone_setting.min_tls_version["primary"].value == "1.2" && cloudflare_zone_setting.always_use_https["primary"].value == "on"
    error_message = "Shared zone baseline must enforce Full (Strict) TLS, min TLS 1.2, and Always Use HTTPS."
  }

  assert {
    condition     = cloudflare_zone_dnssec.this["primary"].status == "active" && cloudflare_dns_record.shared["dmarc"].proxied == false
    error_message = "Shared zone must enable DNSSEC by default and keep TXT records DNS-only."
  }
}

run "invalid_zone_id_is_rejected" {
  command = plan

  variables {
    managed_zones = {
      primary = {
        zone_id = "not-a-32-char-hex-zone-id"
      }
    }
  }

  expect_failures = [var.managed_zones]
}
