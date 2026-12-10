"""
AWS Cost Hygiene — weekly multi-region scan for forgotten, cost-generating resources.
Sends a plain-text report to an SNS topic. Read-only: it never modifies or deletes resources.
"""
import os
import logging
from datetime import datetime, timedelta, timezone

import boto3
from botocore.exceptions import ClientError

logger = logging.getLogger()
logger.setLevel(logging.INFO)

# ---------- Configuration (environment variables) ----------
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
SNAPSHOT_AGE_DAYS = int(os.environ.get("SNAPSHOT_AGE_DAYS", "30"))
REGIONS = os.environ.get("REGIONS", "all")
HOME_REGION = os.environ.get("AWS_REGION", "eu-west-3")  # set automatically by Lambda


# ---------- Helpers ----------

def get_regions():
    """Return regions to scan: from REGIONS (comma-separated) or all enabled regions."""
    if REGIONS != "all":
        return [r.strip() for r in REGIONS.split(",")]
    ec2 = boto3.client("ec2", region_name=HOME_REGION)
    return [r["RegionName"] for r in ec2.describe_regions()["Regions"]]


def paginate(client, operation, result_key, **kwargs):
    """Fetch ALL pages of a paginated API call and return one flat list."""
    items = []
    for page in client.get_paginator(operation).paginate(**kwargs):
        items.extend(page[result_key])
    return items


# ---------- Checks ----------

def find_unattached_volumes(volumes):
    """Check 1: EBS volumes not attached to any instance."""
    return [f"{v['VolumeId']} ({v['Size']} GiB)" for v in volumes if v["State"] == "available"]


def find_old_snapshots(snapshots):
    """Check 2: snapshots older than SNAPSHOT_AGE_DAYS."""
    now = datetime.now(timezone.utc)
    cutoff = now - timedelta(days=SNAPSHOT_AGE_DAYS)
    return [
        f"{s['SnapshotId']} ({s['VolumeSize']} GiB, {(now - s['StartTime']).days} days old)"
        for s in snapshots if s["StartTime"] < cutoff
    ]


def find_stopped_instances(instances):
    """Check 3: stopped EC2 instances (no compute cost, but EBS volumes are still billed)."""
    return [f"{i['InstanceId']} ({i['InstanceType']})" for i in instances if i["State"]["Name"] == "stopped"]


def find_untagged(volumes, snapshots, instances, addresses):
    """Check 4: resources with no tags at all."""
    untagged = [v["VolumeId"] for v in volumes if not v.get("Tags")]
    untagged += [s["SnapshotId"] for s in snapshots if not s.get("Tags")]
    untagged += [i["InstanceId"] for i in instances if not i.get("Tags") and i["State"]["Name"] != "terminated"]
    untagged += [a["AllocationId"] for a in addresses if not a.get("Tags")]
    return untagged


def find_unassociated_eips(addresses):
    """Check 5: Elastic IPs not associated with anything (public IPv4 is billed even when idle)."""
    return [f"{a['AllocationId']} ({a['PublicIp']})" for a in addresses if "AssociationId" not in a]


def find_nat_gateways(nat_gateways):
    """Check 6: active NAT Gateways (billed per hour, even with zero traffic)."""
    return [f"{n['NatGatewayId']} (VPC {n['VpcId']})" for n in nat_gateways if n["State"] in ("pending", "available")]


def find_log_groups_without_retention(log_groups):
    """Check 7: CloudWatch log groups that keep logs forever."""
    return [g["logGroupName"] for g in log_groups if "retentionInDays" not in g]


CHECK_TITLES = {
    "unattached_volumes": "Unattached EBS volumes",
    "old_snapshots": f"Snapshots older than {SNAPSHOT_AGE_DAYS} days",
    "stopped_instances": "Stopped EC2 instances",
    "untagged_resources": "Untagged resources",
    "unassociated_eips": "Unassociated Elastic IPs",
    "nat_gateways": "Active NAT Gateways",
    "log_groups_without_retention": "Log groups without retention",
}


# ---------- Scan ----------

def scan_region(region):
    """Fetch data once per region, then run all checks on it."""
    ec2 = boto3.client("ec2", region_name=region)
    logs = boto3.client("logs", region_name=region)

    volumes = paginate(ec2, "describe_volumes", "Volumes")
    snapshots = paginate(ec2, "describe_snapshots", "Snapshots", OwnerIds=["self"])
    reservations = paginate(ec2, "describe_instances", "Reservations")
    instances = [i for r in reservations for i in r["Instances"]]
    addresses = ec2.describe_addresses()["Addresses"]  # no paginator for this call
    nat_gateways = paginate(ec2, "describe_nat_gateways", "NatGateways")
    log_groups = paginate(logs, "describe_log_groups", "logGroups")

    findings = {
        "unattached_volumes": find_unattached_volumes(volumes),
        "old_snapshots": find_old_snapshots(snapshots),
        "stopped_instances": find_stopped_instances(instances),
        "untagged_resources": find_untagged(volumes, snapshots, instances, addresses),
        "unassociated_eips": find_unassociated_eips(addresses),
        "nat_gateways": find_nat_gateways(nat_gateways),
        "log_groups_without_retention": find_log_groups_without_retention(log_groups),
    }
    return {check: items for check, items in findings.items() if items}  # keep only non-empty checks


# ---------- Report ----------

def build_report(report, errors, region_count):
    """Turn findings into a plain-text email body."""
    total = sum(len(items) for findings in report.values() for items in findings.values())
    lines = [
        "AWS Cost Hygiene report",
        f"Date: {datetime.now(timezone.utc):%Y-%m-%d %H:%M} UTC",
        f"Regions scanned: {region_count}",
        f"Total findings: {total}",
        "",
    ]
    if not report:
        lines.append("No issues found. Your account looks clean.")
    for region, findings in report.items():
        lines.append(f"=== {region} ===")
        for check, items in findings.items():
            lines.append(f"{CHECK_TITLES[check]} ({len(items)}):")
            lines += [f"  - {item}" for item in items]
        lines.append("")
    if errors:
        lines.append("Regions skipped due to errors:")
        lines += [f"  - {e}" for e in errors]
    return total, "\n".join(lines)


# ---------- Entry point ----------

def lambda_handler(event, context):
    regions = get_regions()
    logger.info("Scanning %d regions", len(regions))

    report, errors = {}, []
    for region in regions:
        try:
            findings = scan_region(region)
        except ClientError as e:  # one failing region must not stop the whole scan
            errors.append(f"{region}: {e.response['Error']['Code']}")
            logger.warning("Skipping %s: %s", region, e)
            continue
        if findings:
            report[region] = findings

    total, body = build_report(report, errors, len(regions))
    logger.info(body)

    boto3.client("sns", region_name=HOME_REGION).publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=f"AWS Cost Hygiene: {total} finding(s)",
        Message=body,
    )
    return {"total_findings": total, "regions_with_findings": list(report), "errors": errors}