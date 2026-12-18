# Sentinel policy set manifest (5 policies — fits HCP Terraform Free tier limit
# of 1 policy set / 5 policies, and scales seamlessly on Standard+ VCS policy sets).

policy "mandatory-tags" {
  source            = "./mandatory-tags.sentinel"
  enforcement_level = "hard-mandatory"
}

policy "no-public-s3" {
  source            = "./no-public-s3.sentinel"
  enforcement_level = "hard-mandatory"
}

policy "no-unrestricted-ingress" {
  source            = "./no-unrestricted-ingress.sentinel"
  enforcement_level = "soft-mandatory"
}

policy "allowed-regions" {
  source            = "./allowed-regions.sentinel"
  enforcement_level = "hard-mandatory"
}

policy "no-static-keys" {
  source            = "./no-static-keys.sentinel"
  enforcement_level = "hard-mandatory"
}
