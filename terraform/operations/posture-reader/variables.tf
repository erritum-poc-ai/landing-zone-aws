variable "primary_region" {
  description = "Selected Region of the AWS landing zone."
  type        = string
  default     = "ap-southeast-2"
}

variable "reader_account_id" {
  description = "Expected AWS account ID of the management or log archive reader workspace."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.reader_account_id))
    error_message = "Provide a 12-digit AWS account ID."
  }
}

variable "audit_account_id" {
  description = "AWS audit account ID hosting the daily Lambda checker role."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.audit_account_id)) && var.audit_account_id != var.reader_account_id
    error_message = "Provide a 12-digit audit account ID different from the reader account."
  }
}

variable "reader_scope" {
  description = "Select management for the organization trail or archive for the log archive S3 settings."
  type        = string

  validation {
    condition     = contains(["management", "archive"], var.reader_scope)
    error_message = "reader_scope must be management or archive."
  }
}
