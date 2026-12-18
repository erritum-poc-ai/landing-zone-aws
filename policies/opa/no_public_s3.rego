package erritum.no_public_s3

import rego.v1

public_acls := {"public-read", "public-read-write", "authenticated-read", "website"}

is_create_or_update(rc) if {
	some action in rc.change.actions
	action in {"create", "update"}
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type in {"aws_s3_bucket", "aws_s3_bucket_acl"}
	is_create_or_update(rc)
	acl := rc.change.after.acl
	acl in public_acls
	msg := sprintf("%s sets prohibited public S3 ACL '%s'", [rc.address, acl])
}

deny contains msg if {
	some rc in input.resource_changes
	rc.type in {"aws_s3_bucket_public_access_block", "aws_s3_account_public_access_block"}
	is_create_or_update(rc)
	some flag in ["block_public_acls", "block_public_policy", "ignore_public_acls", "restrict_public_buckets"]
	rc.change.after[flag] != true
	msg := sprintf("%s must set %s = true", [rc.address, flag])
}
