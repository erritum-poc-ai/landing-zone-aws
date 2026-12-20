output "trial_revision" {
  value       = terraform_data.trial.output
  description = "Non-sensitive revision marker for the isolated VCS trial."
}
