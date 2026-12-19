package erritum.allowed_regions

import rego.v1

allowed_regions := {"ap-southeast-2"}

deny contains msg if {
	some _, cfg in input.configuration.provider_config
	cfg.name == "aws"
	region := cfg.expressions.region.constant_value
	not region in allowed_regions
	msg := sprintf("AWS provider region '%s' is outside the approved selected Region %v", [region, allowed_regions])
}

deny contains msg if {
	some rc in input.resource_changes
	startswith(rc.type, "aws_")
	some action in rc.change.actions
	action in {"create", "update"}
	region := rc.change.after.region
	is_string(region)
	region != ""
	not region in allowed_regions
	msg := sprintf("%s targets disallowed AWS region '%s' (allowed: %v)", [rc.address, region, allowed_regions])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type == "aws_account_region"
	some action in rc.change.actions
	action in {"create", "update"}
	region := rc.change.after.region_name
	not region in allowed_regions
	msg := sprintf("%s targets disallowed account Region opt-in '%s'", [rc.address, region])
}
