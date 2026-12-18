package erritum.mandatory_tags

import rego.v1

required_tag_keys := {
	"org",
	"repo",
	"owner",
	"environment",
	"cost-centre",
	"managed-by",
	"data-classification",
}

allowed_environments := {"dev", "staging", "prod", "sandbox"}
allowed_classifications := {"public", "internal", "confidential", "restricted"}

taggable(rc) if {
	rc.change.after.tags_all
}

taggable(rc) if {
	rc.change.after.tags
}

effective_tags(rc) := tags if {
	tags := rc.change.after.tags_all
} else := tags if {
	tags := rc.change.after.tags
} else := {}

is_create_or_update(rc) if {
	some action in rc.change.actions
	action in {"create", "update"}
}

deny contains msg if {
	some rc in input.resource_changes
	startswith(rc.type, "aws_")
	is_create_or_update(rc)
	taggable(rc)
	tags := effective_tags(rc)
	some key in required_tag_keys
	not tags[key]
	msg := sprintf("%s is missing mandatory tag '%s'", [rc.address, key])
}

deny contains msg if {
	some rc in input.resource_changes
	startswith(rc.type, "aws_")
	is_create_or_update(rc)
	taggable(rc)
	tags := effective_tags(rc)
	some key in required_tag_keys
	val := tags[key]
	startswith(upper(val), "REPLACE_ME")
	msg := sprintf("%s uses unresolved placeholder value '%s' for mandatory tag '%s'", [rc.address, val, key])
}

deny contains msg if {
	some rc in input.resource_changes
	startswith(rc.type, "aws_")
	is_create_or_update(rc)
	taggable(rc)
	tags := effective_tags(rc)
	tags.org
	tags.org != "erritum-poc-ai"
	msg := sprintf("%s has invalid org tag '%s' (expected 'erritum-poc-ai')", [rc.address, tags.org])
}

deny contains msg if {
	some rc in input.resource_changes
	startswith(rc.type, "aws_")
	is_create_or_update(rc)
	taggable(rc)
	tags := effective_tags(rc)
	tags.environment
	not tags.environment in allowed_environments
	msg := sprintf("%s has invalid environment tag '%s'", [rc.address, tags.environment])
}

deny contains msg if {
	some rc in input.resource_changes
	startswith(rc.type, "aws_")
	is_create_or_update(rc)
	taggable(rc)
	tags := effective_tags(rc)
	tags["managed-by"]
	tags["managed-by"] != "terraform"
	msg := sprintf("%s has invalid managed-by tag '%s' (expected 'terraform')", [rc.address, tags["managed-by"]])
}

deny contains msg if {
	some rc in input.resource_changes
	startswith(rc.type, "aws_")
	is_create_or_update(rc)
	taggable(rc)
	tags := effective_tags(rc)
	tags["data-classification"]
	not tags["data-classification"] in allowed_classifications
	msg := sprintf("%s has invalid data-classification tag '%s'", [rc.address, tags["data-classification"]])
}
