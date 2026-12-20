# Authentication is supplied via a sensitive HCP Terraform workspace environment
# variable `CLOUDFLARE_API_TOKEN` scoped strictly to Zone Settings Edit + DNS Edit
# on the managed zones. Never commit Cloudflare API tokens or zone IDs to Git.
provider "cloudflare" {}
