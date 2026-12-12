# AWS CLI deployment (PowerShell)

Deploys the same stack as the console option with the **AWS CLI** from **PowerShell**. Same resource names, same IAM policy ([`iam/policy.json`](../iam/policy.json)), same settings.

---

## Requirements

| Tool | Notes |
| --- | --- |
| PowerShell | Windows PowerShell 5.1 or PowerShell 7 |
| AWS CLI v2 | Profile `default`, region `eu-west-3` (set in `config.ps1`) |

---

## Scripts

| Script | What it does |
| --- | --- |
| `config.ps1` | Names, region and settings in one place, helper functions. Account ID and ARNs are resolved at runtime |
| `01-sns.ps1` | SNS topic and email subscription (email passed as a parameter) |
| `02-iam.ps1` | Lambda role with the policy from `iam/policy.json`, scheduler role that can invoke only the function |
| `03-lambda.ps1` | Zips `src/`, creates the log group with 30-day retention, then the function |
| `04-scheduler.ps1` | Weekly schedule, Monday 08:00 `Europe/Warsaw` |
| `05-test.ps1` | Invokes the function with `{}` and prints the result |
| `99-cleanup.ps1` | Deletes everything in reverse order |

The scripts stop on the first error and can be run again: existing resources are updated, not duplicated. Build files (zip, JSON documents) are written to a temp folder outside the repo.

---

## Run

```powershell
.\scripts\01-sns.ps1 -Email <your-email>
.\scripts\02-iam.ps1
.\scripts\03-lambda.ps1
.\scripts\04-scheduler.ps1
# confirm the subscription link in the email, then:
.\scripts\05-test.ps1
```

Cleanup:

```powershell
.\scripts\99-cleanup.ps1
```
