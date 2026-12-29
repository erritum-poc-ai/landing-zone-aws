variable "control_rollout_approved" {
  description = "Set only after the owner approves the cost, scope and prerequisite review in docs/aws-nine-controls.md."
  type        = bool
  default     = false
  validation {
    condition     = var.control_rollout_approved == true
    error_message = "This is a proposal. An approved change record and verified prerequisites are required before rollout."
  }
}
