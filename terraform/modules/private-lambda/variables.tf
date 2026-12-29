variable "name" {
  description = "Name of the function or replication role."
  type        = string
}
variable "account" {
  description = "Expected AWS account ID."
  type        = string
}
variable "region" {
  description = "Approved primary AWS Region."
  type        = string
}
variable "role" {
  description = "Lambda execution role name."
  type        = string
}
variable "cidr" {
  description = "Dedicated RFC1918 network."
  type        = string
  validation {
    condition     = can(cidrsubnet(var.cidr, 2, 3)) && can(regex("^(10\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|192\\.168\\.).*/24$", var.cidr)) && try(cidrhost(var.cidr, 0) == split("/", var.cidr)[0], false)
    error_message = "Allocate an aligned RFC1918 /24 approved by the network owner."
  }
}

variable "zone_ids" {
  description = "Pinned pair of Sydney zone IDs."
  type        = tuple([string, string])
  validation {
    condition     = length(distinct(var.zone_ids)) == 2 && alltrue([for z in var.zone_ids : can(regex("^apse2-az[0-9]+$", z))])
    error_message = "Pin two distinct Sydney Availability Zone IDs. The first hosts the NAT gateway."
  }
}
