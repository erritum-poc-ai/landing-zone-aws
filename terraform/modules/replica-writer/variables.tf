variable "account" {
  description = "Expected AWS account ID."
  type        = string
}
variable "source_bucket" {
  description = "Source bucket ARN."
  type        = string
}
variable "source_key" {
  description = "Sydney encryption key ARN."
  type        = string
}
variable "destination_bucket" {
  description = "Melbourne vault ARN."
  type        = string
}
variable "destination_key" {
  description = "Melbourne encryption key ARN."
  type        = string
}
variable "name" {
  description = "Name of the function or replication role."
  type        = string
}
