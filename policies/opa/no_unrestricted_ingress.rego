package erritum.no_unrestricted_ingress

import rego.v1

unrestricted_cidrs := {"0.0.0.0/0", "::/0"}

is_create_or_update(rc) if {
	some action in rc.change.actions
	action in {"create", "update"}
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_security_group"
	is_create_or_update(rc)
	some rule in rc.change.after.ingress
	some cidr in rule.cidr_blocks
	cidr in unrestricted_cidrs
	msg := sprintf("%s allows unrestricted IPv4 ingress from %s", [rc.address, cidr])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_security_group"
	is_create_or_update(rc)
	some rule in rc.change.after.ingress
	some cidr in rule.ipv6_cidr_blocks
	cidr in unrestricted_cidrs
	msg := sprintf("%s allows unrestricted IPv6 ingress from %s", [rc.address, cidr])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_security_group_rule"
	is_create_or_update(rc)
	rc.change.after.type == "ingress"
	some cidr in rc.change.after.cidr_blocks
	cidr in unrestricted_cidrs
	msg := sprintf("%s allows unrestricted IPv4 ingress from %s", [rc.address, cidr])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_vpc_security_group_ingress_rule"
	is_create_or_update(rc)
	cidr := rc.change.after.cidr_ipv4
	cidr in unrestricted_cidrs
	msg := sprintf("%s allows unrestricted IPv4 ingress from %s", [rc.address, cidr])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_vpc_security_group_ingress_rule"
	is_create_or_update(rc)
	cidr := rc.change.after.cidr_ipv6
	cidr in unrestricted_cidrs
	msg := sprintf("%s allows unrestricted IPv6 ingress from %s", [rc.address, cidr])
}
