"""Incremental USD per month, before tax and credits. See docs/aws-nine-controls.md."""
from decimal import Decimal as D
import csv
import sys

# Aggregate both accounts, including all three replicas. No live account data.
CASES = {
    "Small": (1000, 1, 10, 1000, 1, 1, 0.1, 4000, 0.1),
    "Planning": (10000, 10, 100, 10000, 10, 10, 1, 40000, 1),
    "High": (100000, 100, 1000, 100000, 100, 100, 10, 400000, 10),
}


def estimate(inputs, gateways=2):
    config, sent, stored, puts, nat, cross, flow, kms, regional = map(lambda n: D(str(n)), inputs)
    if gateways not in (2, 4) or any(n < 0 for n in inputs):
        raise ValueError("Use two or four gateways and non-negative usage")
    return {
        "NAT hours": gateways * 730 * D("0.059"),
        "Public IPv4": gateways * 730 * D("0.005"),
        "Three initial CMKs": D(3),
        "AWS Config": config * D("0.003"),
        "Sydney to Melbourne": sent * D("0.08"),
        "Replica storage": stored * D("0.025"),
        "Replica PUTs": puts * D("0.0000055"),
        "NAT processed": nat * D("0.059"),
        "Inter-AZ billable GB": cross * D("0.01"),
        "Flow log delivery": flow * D("0.335"),
        "KMS requests": kms * D("0.000003"),
        "Sydney artifacts and logs": regional * D("0.025"),
    }


if __name__ == "__main__":
    writer = csv.writer(sys.stdout)
    writer.writerow(["Incremental monthly USD", *CASES])
    columns = [estimate(v) for v in CASES.values()]
    for key in columns[0]:
        writer.writerow([key, *(str(c[key]) for c in columns)])
    writer.writerow(["Total", *(f"{sum(c.values()):.2f}" for c in columns)])
    writer.writerow(["Four NATs at same usage", *(f"{sum(estimate(v, 4).values()):.2f}" for v in CASES.values())])
