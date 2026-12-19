package erritum.allowed_regions

import rego.v1

test_selected_region_allowed if {
	some selected in allowed_regions
	count(deny) == 0 with input as {"configuration": {"provider_config": {"aws": {"name": "aws", "expressions": {"region": {"constant_value": selected}}}}}, "resource_changes": []}
}

test_other_opt_in_denied if {
	count(deny) == 1 with input as {"resource_changes": [{"address": "aws_account_region.other", "type": "aws_account_region", "change": {"actions": ["create"], "after": {"region_name": "xx-synthetic-999"}}}]}
}

test_selected_opt_in_allowed if {
	some selected in allowed_regions
	count(deny) == 0 with input as {"resource_changes": [{"address": "aws_account_region.selected", "type": "aws_account_region", "change": {"actions": ["create"], "after": {"region_name": selected}}}]}
}

test_other_region_denied if {
	count(deny) == 1 with input as {"configuration": {"provider_config": {}}, "resource_changes": [{"address": "aws_s3_bucket.example", "type": "aws_s3_bucket", "change": {"actions": ["create"], "after": {"region": "xx-synthetic-999"}}}]}
}
