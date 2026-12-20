# Platform Layer: Shared Cloudflare Foundation (`terraform/cloudflare/`)

Manages shared Cloudflare zone security baselines and shared root/apex DNS records (CAA, SPF/DKIM/DMARC, verification records) across all onboarded application repositories (`stock-compare`, `abs-explorer`, etc.).

## Ownership boundary

- **Owned here (`erritum-lz-cloudflare`):** Root zone settings (`ssl = strict`, `min_tls_version = 1.2`, `always_use_https = on`, `tls_1_3 = on`, DNSSEC) and shared apex/email/CAA DNS records.
- **Owned in each app repo (`<repo>/infra/`):** App-specific subdomain records (e.g., `dev.stock-compare.<domain>`, `api-dev.stock-compare.<domain>`) and AWS ACM DNS-validation CNAMEs (`proxied = false`), using a least-privilege zone-scoped DNS-Edit `CLOUDFLARE_API_TOKEN` stored as a sensitive HCP workspace variable.
