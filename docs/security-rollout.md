# Audit delivery and monitoring rollout

Keep the schedules unchanged. Review the cost of two customer-managed keys, X-Ray traces, CloudWatch ingestion and storage before approving any apply. The organization trail continues writing to its immutable archive.

1. In each of the audit and log archive accounts verify ownership of a dedicated, private S3 server-access log destination named `lz-access-<account-id>-<region>` in the source Region. These are external prerequisites. Use SSE-S3, block public access, enforce TLS and configure retention. Do not enable Requester Pays, Object Lock or recursive delivery. Grant logging.s3.amazonaws.com only s3:PutObject under each matching prefix with aws:SourceAccount and aws:SourceArn restricted to the source. Use `audit_config/` in audit and `log_archive/` and `backup/` in log archive. Stop if any destination or permission is missing.
2. Review the security and operations plans against existing state. Confirm the execution roles can use the new keys, pass the scoped trail role and configure logging. Reject any replacement of a bucket, trail or recorder. Approve changes through the existing workspace process.
3. Verify a fresh Config snapshot uses the audit key and authorized readers can decrypt it. Existing objects retain their original encryption. Verify both trail destinations, including organization member streams, and check access logs after the delivery delay. Check both Lambda traces and existing alarms on their next scheduled runs.
4. For delivery failures preserve the keys, data and reader permissions. Restore the prior routing in a reviewed plan before changing retention. Never delete a key needed by retained data.

## Cost and activation review

Merging the source does not provision AWS resources. This rollout is for a future deployment only. Do not bootstrap accounts, restore workspaces or enable schedules as part of code review.

The Sydney list prices below use the December 2026 AWS Price List API offers for [KMS](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/awskms/current/ap-southeast-2/index.json), [CloudWatch](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonCloudWatch/current/ap-southeast-2/index.json), [S3](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AmazonS3/current/ap-southeast-2/index.json) and [X-Ray](https://pricing.us-east-1.amazonaws.com/offers/v1.0/aws/AWSXRay/current/ap-southeast-2/index.json). Figures are USD before tax, discounts and free tiers.

| Incremental item | Planning rate |
| --- | --- |
| Two new symmetric KMS keys | $2/month initially, plus billable rotated key versions and $0.03 per 10,000 ordinary requests |
| Standard CloudWatch Logs | $0.67/GB ingested and $0.033/GB-month stored for the 365-day trail copy |
| S3 Standard access logs | $0.025/GB-month at the first tier, plus applicable requests and lifecycle costs |
| X-Ray | $5 per million stored traces and $0.50 per million accessed |

For example, two initial key versions, 10,000 ordinary KMS calls, 1 GB ingested, 12 GB-months of log storage, 1 GB-month of access logs and 1,000 traces stored and accessed come to about $3.13/month before other requests. This example excludes the underlying landing zone and is not a spending cap. Reprice with actual volumes and obtain budget approval before deployment.

For a new installation, create the account-specific destinations before the source workspaces plan. Verify bucket ownership and Region, then validate delivery grants for the source buckets against the audit and archive execution roles. The management execution role needs permission to pass the CloudWatch delivery role to CloudTrail. Restrict that grant to the named role and service. Confirm the plan contains no deletion or replacement of existing protected resources. Keep the reviewed plan and post-apply evidence in the private operations journal.

## Standing access, routing metadata and backup concurrency

Review the three changes independently before any apply. Keep the existing
region, budget, recorder scope and disabled schedules. Stop if a precondition
cannot be verified.

1. **Identity Center.** The existing platform-admin permission set retains its
   name and account assignments to preserve role references. Its new policy is
   SecurityAudit. Inventory all assigned groups, including extra assignments,
   and confirm that routine writes use the approved deployment roles. Verify
   independent MFA recovery in every account using the
   [incident procedure](runbooks/incident-and-postmortem.md) before detaching
   AdministratorAccess. Confirm read access and a denied write in a test
   account. If recovery depends on this permission set, block rollout.
2. **Parameter Store.** Only non-secret account routing data belongs here.
   Standard SecureString uses the regional AWS managed SSM key. It has no
   customer key rental fee or custom key policy. Restrict access with SSM IAM
   paths and keep Terraform state protected. Confirm KMS request usage stays
   within the current allowance. Check the plan for replacement of existing
   String parameters. If conversion requires replacement, migrate readers
   through a staged parallel path before retiring the old parameter. Verify
   every client requests decryption and resolves exactly the old value in its
   own account. Do not print decrypted values or use these paths for secrets.
3. **Backup Lambda.** Reserved concurrency limits in-flight backups to one.
   No provisioned concurrency is requested. Check the log archive account in
   the approved region with `aws lambda get-account-settings --region "$AWS_REGION" --query AccountLimit.UnreservedConcurrentExecutions`.
   Before the first reservation require at least 101 unreserved executions
   so that 100 remain. Confirm the deployment role can manage the reservation
   and inspect retries, throttling and dead-letter delivery before scheduling.
   If the quota is insufficient, leave the current deployment unchanged.
