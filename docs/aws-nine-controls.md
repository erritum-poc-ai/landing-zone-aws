# AWS security proposal and incremental cost estimate

**Review only.** No deployment, live plan, quota change, account opt-in or billing change is authorized. Keep the current Sydney-only boundary and schedules until a separate owner decision. All three Terraform roots reject a plan by default through `control_rollout_approved`. Mock tests opt in only with synthetic data.

## Cost decision

The planning case adds **US$130.96/month** or roughly **US$1,572/year** before tax and credits. This is a scenario, not a forecast or a spending cap. No live account usage was available. Recalculate with actual monthly volumes before approval using `python scripts/estimate_controls.py`. The totals below are incremental to the existing deployment, aggregated across both accounts.

| Monthly assumption | Small | Planning | High |
|---|---:|---:|---:|
| Additional continuous Config items | 1,000 | 10,000 | 100,000 |
| GB copied to Melbourne | 1 | 10 | 100 |
| Replica GB-months including versions | 10 | 100 | 1,000 |
| Replication PUTs | 1,000 | 10,000 | 100,000 |
| GB processed by NAT | 1 | 10 | 100 |
| Billable inter-zone GB, both directions combined | 1 | 10 | 100 |
| Flow log GB delivered to S3 | 0.1 | 1 | 10 |
| Additional KMS operations | 4,000 | 40,000 | 400,000 |
| Sydney release and log GB-months | 0.1 | 1 | 10 |
| **Two NATs, USD/month** | **99.89** | **130.96** | **441.69** |
| Four NATs, same usage, USD/month | 193.33 | 224.40 | 535.13 |

One zonal NAT per account is the main cost and a single point of egress failure. Two NATs at 730 hours cost $86.14 plus $7.30 for public IPv4. Three initial replica keys add $3 for a fixed modeled $96.44. The four-NAT comparison adds two gateways and addresses, holding traffic constant. It would require separate zone-local routes. No funded shared egress exists. A later shared design needs a routing, isolation and transit cost review.

The planning case adds $30 for Config, $3.355 for replica transfer, storage and writes, $0.69 for NAT processing and inter-zone traffic, $0.335 for flow delivery, $0.12 for KMS requests and $0.025 for Sydney storage. Exclusions include initial inventory spikes, historical backfill, rule evaluations, internet egress, auxiliary S3 requests, key rotations, restores and incident traffic. Measure those separately, especially before backfilling or accepting a longer retention period. Start with S3 Standard. Reassess Intelligent-Tiering only after measuring file sizes and access frequency. Daily Config recording costs four times as much per item as continuous recording and only saves money for eligible resources with more than four changes per day. Continuous coverage is retained.

### Minimum-cost choices

**Recommendation for a zero-spend POC.** Leave the AWS deployment unchanged. Run the offline package and mocked verification steps locally. This costs $0 in incremental AWS charges and leaves the nine live controls outstanding. A signed deployment is the first change worth considering. Do not enable the combined proposal to try just one phase. Prepare a separate reviewed change for the chosen subset.

| Optional scope | Findings addressed | Illustrative incremental USD/month |
|---|---:|---:|
| Signing only | 2 of 9 | Under $0.01 for the example below, assuming no new key rental |
| Signing plus full Config | 4 of 9 | About $3 small or $30 planning, plus ancillary charges |
| Above plus three replicas | 7 of 9 | About $6.35 small or $36.48 planning |
| All nine with private egress | 9 of 9 | $99.89 small or $130.96 planning |

For signing, model 20 releases per month, each with a 1 MB source and a 1 MB signed archive retained for 30 days. About 0.04 GB-months at $0.025, 40 writes at $0.0055/1,000 and 40 reads at $0.0044/10,000 total about $0.00124 before auxiliary requests. Use a pre-approved private, versioned release bucket with S3-managed encryption where permitted. Keep active rollback artifacts. No zero bill is guaranteed. The seven-control estimates allocate the modeled KMS requests to replication and exclude VPC, flow logs and cross-zone costs. The controls left open in that option are both private Lambda attachments.

No existing approved private egress was identified. IPv6-only egress cannot be relied on for every required HTTPS destination. A self-managed NAT instance adds patching, monitoring and failover work and still incurs compute and public address costs. Prefer deferring VPC attachment over deploying an unmaintained gateway. Neither signing alone nor bypassing AWS Config recording makes the full set free.

### Rate references

Public AWS prices checked 29 December 2026, USD. Rate units use GB and hours as billed.

| Service | Price used | Reference |
|---|---|---|
| Sydney NAT | $0.059/hour and $0.059/GB | [EC2 price list](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonEC2/current/ap-southeast-2/index.csv) |
| IPv4 | $0.005/address-hour | [VPC](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonVPC/current/ap-southeast-2/index.json) |
| Data transfer | $0.08/GB Sydney to Melbourne, $0.01/GB regional | [AWSDataTransfer](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSDataTransfer/current/ap-southeast-2/index.json) |
| Config | $0.003/continuous item, $0.012/daily item | [AWSConfig](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSConfig/current/ap-southeast-2/index.json) |
| S3 Standard | $0.025/GB-month, $0.0055/1,000 PUTs | [Melbourne](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonS3/current/ap-southeast-4/index.json) and [Sydney](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonS3/current/ap-southeast-2/index.json) |
| Keys | $1/key-month, $0.03/10,000 ordinary requests | [KMS](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/awskms/current/ap-southeast-4/index.json) |
| Flow logs | $0.335/GB delivered to S3 | [CloudWatch](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCloudWatch/current/ap-southeast-2/index.json) |
| Lambda signing | No additional Signer fee | [AWS Signer pricing](https://docs.aws.amazon.com/signer/latest/developerguide/Welcome.html) |

## Rollout requirements

This branch defines the Sydney workload changes. The independently administered destination buckets, keys, signing profiles and release buckets below are **prerequisites**. The proposal does not create them. Stop if any prerequisite is missing. Review the region policy, SCPs, billing allowance, key policies and HCP access before any rollout. Never broaden the global region allowlist just to make replication work. Approve a narrow exception for the three Melbourne vaults and their keys. The source provider remains in Sydney, so its region check alone cannot enforce the destination boundary.

1. **Lambda signing (CKV_AWS_272 twice).** In the audit and archive accounts respectively, a release administrator must provision the Sydney profiles `erritum_posture` and `erritum_state_backup` using AWSLambda-SHA384-ECDSA. Pin the profile version ARN as a protected workspace input independent of the ZIP publisher. Require a private, versioned, encrypted `lz-releases-ACCOUNT-ap-southeast-2` bucket per account. Restrict source uploads, signing and signed-object reads to separate reviewed roles. Prevent untrusted writes to signed prefixes. Expire unsigned inputs after seven days and retain the active and previous signed versions for rollback. Keep version-specific GetObject and KMS permissions with the deployment role. The runtime role needs neither release nor signing access.
2. **Config (CKV2_AWS_45 and CKV2_AWS_48).** Obtain approval for continuous recording of all supported types including global IAM in the Sydney audit account. Inspect the initial inventory, Config delivery status and first billing sample. Recheck on every new supported type.
3. **Replication (CKV_AWS_144 three times).** Use the same owner account as each source. Pre-provision private, versioned Melbourne vaults named `lz-dr-KIND-ACCOUNT-ap-southeast-4` for trail and backup in log archive and config in audit. Use one regional rotating customer-managed symmetric key per vault and supply its ARN as `KIND_replica_key_arn`. Keep TLS-only access, access logging, public access blocks and BucketOwnerEnforced. Restrict backup reads to the approved recovery role. Grant each dedicated replication role only its target bucket and key. Mirror source retention, including CloudTrail Object Lock mode and duration, and expire obsolete backup copies after the approved recovery window. Reject any plan replacing a source bucket or key. Check versioning, encryption and access using `scripts/check_replica_vault.py` with the owner, kind and key. Separately inspect the actual IAM, retention and lifecycle policies. Replication covers new versions. Historical data needs separately approved Batch Replication. Delete markers remain local. Verify replica status and a read-only recovery exercise before relying on the copies.
4. **Private execution (CKV_AWS_117 twice).** Allocate two distinct nonoverlapping RFC1918 /24 ranges, one for each account. Supply `runtime_cidr` and two pinned Sydney `runtime_zone_ids` to each operations root. Confirm EIP quotas and pre-authorize VPC flow delivery to the existing regional access-log sinks. Verify no existing bucket policy gets overwritten. Allow Lambda to manage ENIs, with an explicit deny for function code. Only outbound TCP 443 is permitted by the runtime security group. This does not enforce hostnames. Test HCP, GitHub and AWS endpoints from both subnets. Test the single-NAT outage and alert path before scheduling.

### Release and recovery

Run `python scripts/sign_lambda.py posture` or `python scripts/sign_lambda.py state_backup` offline from a reviewed checkout to obtain the deterministic source digest. Only after approval, the separate signing operator may add `--publish`, `--account`, `--profile-version-arn` and `--approved-source-sha256`. Review the returned `release` object, its exact version and signed SHA-256. Supply it unchanged to the corresponding root. Enforce signature validation on the function, verify the deployed digest and test rejection of an unsigned ZIP in isolation. Existing unsigned functions require an explicit signed code update. Never rely on attaching the configuration alone.

Keep schedules disabled during verification. Set the approval input only after recording owner consent for the specific plan. Use a speculative plan and Access Analyzer review before a separately authorized apply. Check IAM role boundaries, iam:PassRole, object ownership and service quotas. Verify that no existing resource is unexpectedly replaced. Test signing, networking and replication in isolation before enabling the combined roots. On failure stop schedules, restore the previous trusted signed version and reviewed routing, revert recording scope through review, and preserve keys, locked versions and historical logs. Do not disable signature enforcement or remove protections to recover.
