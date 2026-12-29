# Audit AWS Config recorder

This proposal changes the audit account recorder in Sydney from the scoped CSPM list to continuous recording of all supported types, including global IAM types. The management and workload accounts do not receive new recorders. The organisation aggregator remains separate.

## Recording scope and cost

Review [the estimate and rollout gates](../aws-nine-controls.md) before any change. Newly supported types can increase item counts automatically. Compare daily item counts and the initial inventory against the prior month. Keep continuous recording for existing security controls. Confirm the regional access log sink and Melbourne replica vault before rollout.

## Deployment and verification

1. Confirm the selected Region in AWS Settings > View all projects > Overview > Additional Info > Region. Before deployment check that the audit account has no existing customer-managed recorder, delivery channel, conflicting service-linked role or same-name bucket; AWS Config permits only one customer-managed recorder and one channel per account and Region. Import existing managed resources rather than replacing them blindly.
2. Review the HCP security workspace plan and all policy documents; validate resource policies with IAM Access Analyzer. Check that no existing resources or other accounts are changed. Confirm short-lived deployment permissions and remove any temporary grants afterwards.
3. After the approved apply, check the audit account's recorder status and the delivery channel's history/snapshot delivery status. Verify the bucket receives Config history without exposing its contents, and inspect Security Hub CSPM standards and Config.1 after AWS has had time to generate service-linked rules.
4. A recorder reporting `recording` is not proof all controls are covered; compare its resource list to the currently enabled standards and investigate `WARNING` or missing findings. Record outcomes and estimated/observed costs in the issue.
5. Review whether to keep or remove the created resources with the project owner; retain configuration history according to policy before considering cleanup.
