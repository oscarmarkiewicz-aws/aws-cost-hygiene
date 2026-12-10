# AWS Cost Hygiene

Serverless weekly report that scans **all enabled AWS regions** for forgotten, cost-generating resources and emails the findings via Amazon SNS.
Built with **AWS Lambda (Python, boto3)**, **Amazon EventBridge Scheduler**, **Amazon SNS**, **IAM (least privilege)** and **Amazon CloudWatch Logs**.

> **Read-only:** the function only reports. It never modifies or deletes resources.

---

## What it checks

| #   | Check                                                 | Why it matters                                             |
| --- | ----------------------------------------------------- | ---------------------------------------------------------- |
| 1   | Unattached EBS volumes                                | Billed per GB even when not used by any instance           |
| 2   | Snapshots older than `SNAPSHOT_AGE_DAYS` (default 30) | Old backups pile up silently                               |
| 3   | Stopped EC2 instances                                 | No compute cost, but attached EBS volumes are still billed |
| 4   | Untagged resources                                    | No owner = nobody knows if it can be deleted               |
| 5   | Unassociated Elastic IPs                              | Public IPv4 addresses are billed even when idle            |
| 6   | NAT Gateways                                          | Billed per hour, even with zero traffic                    |
| 7   | CloudWatch log groups without retention               | Logs are kept forever and keep growing                     |

---

## Architecture

```mermaid
flowchart LR
    SCH["EventBridge Scheduler<br/>weekly cron, Mon 08:00"] -->|invokes| FN["Lambda<br/>cost-hygiene-scanner"]
    ROLE["IAM execution role<br/>least privilege"] -.->|attached to| FN
    FN -->|read-only Describe calls| API["All enabled regions<br/>EC2, EBS, Elastic IPs,<br/>NAT Gateways, CloudWatch Logs"]
    FN -->|publishes report| SNS["SNS topic<br/>cost-hygiene-report"]
    SNS --> MAIL["Email"]
    FN -->|writes logs| CW["CloudWatch Logs<br/>30-day retention"]
```

---

## How it works

1. EventBridge Scheduler invokes the Lambda function once a week.
2. The function gets the list of enabled regions (or uses the `REGIONS` variable).
3. In each region it fetches EC2, EBS, Elastic IP, NAT Gateway and CloudWatch Logs data (with paginators) and runs all 7 checks.
4. Findings are grouped by region and published to an SNS topic.
5. SNS delivers the report by email.

---

## Repository structure

```text
aws-cost-hygiene/
├── src/
│   └── lambda_function.py   # Lambda code (7 checks, multi-region scan)
├── iam/
│   └── policy.json          # Least-privilege IAM policy
├── docs/
│   └── screenshots/
├── .gitignore
└── README.md
```

---

## Configuration

| Variable            | Default | Description                                                 |
| ------------------- | ------- | ----------------------------------------------------------- |
| `SNS_TOPIC_ARN`     | —       | Topic that receives the report                              |
| `SNAPSHOT_AGE_DAYS` | `30`    | Age threshold for check 2                                   |
| `REGIONS`           | `all`   | `all` or a comma-separated list, e.g. `eu-west-3,us-east-1` |


---

## Deployment

### Option A — AWS Console

#### Part 1 — SNS topic and email subscription

**What I did:** Created a Standard SNS topic for the weekly report and subscribed my email address to it.

| Setting | Value |
|---|---|
| Type | Standard |
| Name | `cost-hygiene-report` |
| Display name | `AWS Cost Hygiene` |
| Encryption | Off |
| Tags | `Project = aws-cost-hygiene` |
| Subscription | Email (confirmed) |

![SNS topic](docs/screenshots/cost-hygiene-p1-sns-topic.png)

#### Part 2 — IAM role for Lambda

**What I did:** Created a least-privilege IAM role for the Lambda function: read-only `Describe*` access for the scan, publish rights to a single SNS topic, and write access only to the function's own log group. Policy: [`iam/policy.json`](iam/policy.json).

| Setting | Value |
|---|---|
| Role name | `cost-hygiene-lambda-role` |
| Trusted entity | AWS service: Lambda |
| Policy | `cost-hygiene-lambda-policy` (customer managed) |
| Scan permissions | `ec2:Describe*` (6 actions), `logs:DescribeLogGroups` — read-only |
| SNS | `sns:Publish` on `cost-hygiene-report` only |
| Logs | Own log group `/aws/lambda/cost-hygiene-scanner` only |
| Tags | `Project = aws-cost-hygiene` |

![IAM role](docs/screenshots/cost-hygiene-p2-iam-role.png)

#### Part 3 — Lambda function

**What I did:** Created the Lambda function with Python runtime, attached the least-privilege role from Part 2, raised the timeout for the multi-region scan and configured it with environment variables.

| Setting | Value |
|---|---|
| Function name | `cost-hygiene-scanner` |
| Runtime | Python 3.15 (Amazon Linux 2023) |
| Architecture | x86_64 |
| Execution role | `cost-hygiene-lambda-role` |
| Timeout | 300 s (a full scan of all regions takes ~39 s in Lambda) |
| Memory | 256 MB |
| Environment variables | `SNS_TOPIC_ARN`, `SNAPSHOT_AGE_DAYS=30`, `REGIONS=all` |
| Log retention | 30 days on `/aws/lambda/cost-hygiene-scanner` (the scanner flagged its own log group on the first run) |
| Tags | `Project = aws-cost-hygiene` |

![Lambda configuration](docs/screenshots/cost-hygiene-p3-lambda-config.png)
#### Part 4 — Lambda code

**What I did:** Deployed the scanner code from [`src/lambda_function.py`](src/lambda_function.py). The function fetches data once per region, runs all 7 checks, builds a plain-text report and publishes it to SNS. A failing region is logged and skipped, so one error never stops the whole scan.

| Function | Purpose |
|---|---|
| `lambda_handler` | Entry point: loops over regions, builds and sends the report |
| `get_regions` | All enabled regions or the list from `REGIONS` |
| `paginate` | Fetches all pages of an API call |
| `scan_region` | Collects EC2, EBS, EIP, NAT Gateway and log group data, runs the checks |
| `find_*` (7 functions) | One function per check |
| `build_report` | Formats findings into the email body |

![Lambda code](docs/screenshots/cost-hygiene-p4-lambda-code.png)


#### Part 5 — Manual test, CloudWatch Logs, email report

**What I did:** Created test resources in eu-west-3 (unattached volumes, a snapshot, a stopped instance, an Elastic IP), temporarily set `SNAPSHOT_AGE_DAYS=0` so the fresh snapshot is reported, and invoked the function with an empty test event. The function scanned all enabled regions, logged the report to CloudWatch and delivered it by email.

| Item       | Result                                                               |
| ---------- | -------------------------------------------------------------------- |
| Test event | `{}`                                                                 |
| Status     | Succeeded                                                            |
| Duration   | ~39 s for all 17 enabled regions (max memory used: 118 MB of 256 MB) |
| Findings   | 12 findings in eu-west-3, 0 region errors                            |

![Test result](docs/screenshots/cost-hygiene-p5-test-result.png)

![CloudWatch logs](docs/screenshots/cost-hygiene-p5-cloudwatch-logs.png)

![Email report](docs/screenshots/cost-hygiene-p5-email-report.png)

#### Part 6 — EventBridge Scheduler (weekly)

**What I did:** Created an EventBridge Scheduler schedule that invokes the Lambda function every Monday at 08:00 Warsaw time. The scheduler uses its own role that is allowed to invoke only this function.

| Setting              | Value                                       |
| -------------------- | ------------------------------------------- |
| Schedule name        | `cost-hygiene-weekly`                       |
| Expression           | `cron(0 8 ? * MON *)`                       |
| Timezone             | `Europe/Warsaw`                             |
| Flexible time window | Off                                         |
| Target               | Lambda `cost-hygiene-scanner`, payload `{}` |
| Execution role       | `cost-hygiene-scheduler-role`               |
| State                | Enabled                                     |

![Scheduler](docs/screenshots/cost-hygiene-p6-scheduler.png)

#### Part 7 — Cleanup

**What I did:** Removed the test resources right after the test, then removed the console stack in reverse order of creation.

**Test resources**
- [x] Terminate the test EC2 instance (root volume is deleted with it)
- [x] Delete the test snapshot and both test EBS volumes
- [x] Release the test Elastic IPs

**Console stack**
- [x] EventBridge Scheduler: delete schedule `cost-hygiene-weekly`
- [x] IAM: delete role `cost-hygiene-scheduler-role`
- [x] Lambda: delete function `cost-hygiene-scanner`
- [x] CloudWatch Logs: delete log group `/aws/lambda/cost-hygiene-scanner`
- [x] IAM: delete role `cost-hygiene-lambda-role` and policy `cost-hygiene-lambda-policy`
- [x] SNS: delete subscription and topic `cost-hygiene-report`


---

## Sample report

Example email from the test run (resource IDs shortened):

```text
AWS Cost Hygiene report
Date: 2026-12-10 21:20 UTC
Regions scanned: 17
Total findings: 12

=== eu-west-3 ===
Unattached EBS volumes (2):
  - vol-0582xxxx (1 GiB)
  - vol-0efaxxxx (1 GiB)
Snapshots older than 0 days (1):
  - snap-03ccxxxx (1 GiB, 0 days old)
Stopped EC2 instances (1):
  - i-0818xxxx (t3.micro)
Untagged resources (6):
  - vol-0efaxxxx, vol-0a32xxxx, snap-03ccxxxx, i-0818xxxx, eipalloc-0fc9xxxx, eipalloc-0455xxxx
Unassociated Elastic IPs (2):
  - eipalloc-0fc9xxxx (x.x.x.x)
  - eipalloc-0455xxxx (x.x.x.x)
```
![Email report](docs/screenshots/cost-hygiene-p5-email-report.png)
---

## Cost estimate

The whole stack runs within the AWS Free Tier — a weekly run costs effectively nothing.

---

## Security

- IAM role with read-only `Describe*` permissions, `sns:Publish` to a single topic and CloudWatch Logs only.
- Read-only scan — the IAM policy contains no write or delete actions on scanned resources.
- No credentials, account IDs or ARNs in this repository — placeholders only.

---

## Next steps

- **v2 checks:** idle Load Balancers, old AMIs, stopped RDS instances
- **Terraform version** of the whole stack
- **Slack notifications** in addition to email

---

## Summary

- **Python and boto3:** paginated API calls, seven independent checks, and per-region error handling so one failing region does not stop the scan.
- **Serverless scheduling:** a Lambda function invoked weekly by EventBridge Scheduler in a defined time zone, with reports delivered through SNS.
- **Least-privilege IAM:** separate roles for the function and the scheduler; the function has read-only scan access and can publish to one SNS topic.
- **Multi-region scanning and observability:** all enabled regions are scanned in one run, with results and errors logged to CloudWatch Logs (30-day retention).