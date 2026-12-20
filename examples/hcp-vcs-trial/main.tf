terraform {
  required_version = ">= 1.17.0, < 1.18.0"
}

# Terraform's built-in resource keeps the experiment independent of cloud
# providers, credentials, and customer infrastructure.
resource "terraform_data" "trial" {
  input = "native-vcs-trial-v1"
}
