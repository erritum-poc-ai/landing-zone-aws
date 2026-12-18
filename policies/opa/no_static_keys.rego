package erritum.no_static_keys

import rego.v1

forbidden_types := {
	"aws_iam_access_key",
	"aws_iam_user",
	"aws_iam_user_login_profile",
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type in forbidden_types
	some action in rc.change.actions
	action in {"create", "update"}
	msg := sprintf("%s (%s) is prohibited — use IAM Identity Center for humans and HCP Terraform OIDC for automation", [rc.address, rc.type])
}
