# Terraform deployment

Deploys the same stack as the console and CLI options with **Terraform**: SNS topic and email subscription, IAM roles and policy, Lambda function with its log group, EventBridge Scheduler schedule. Same resource names.

---

## Requirements

| Tool | Version |
| --- | --- |
| Terraform | >= 1.17.0 |
| AWS provider | `hashicorp/aws ~> 6.0` |
| Archive provider | `hashicorp/archive ~> 2.8` |

---

## Files

```text
terraform/
├── versions.tf      # Terraform and provider versions
├── providers.tf     # AWS provider, default tags
├── backend.tf       # S3 backend with use_lockfile
├── variables.tf     # Email, schedule, retention, scan settings
├── main.tf          # SNS, IAM, Lambda, log group, scheduler
└── outputs.tf
```

---

## State

Remote state in the shared S3 state bucket, key `aws-cost-hygiene/terraform.tfstate`, S3-native locking (`use_lockfile = true`). The bucket name is passed at `init`, so no account ID is stored in the repo.

---

## Run

```powershell
terraform init -backend-config="bucket=<state-bucket-name>"
terraform plan -var="report_email=<your-email>" -out tfplan
terraform apply tfplan
# confirm the subscription link in the email
```

The email is passed with `-var` only, it is not stored in any file. The Lambda zip is built into `build/`, which is ignored by git.

Destroy:

```powershell
terraform plan -destroy -var="report_email=<your-email>" -out tfplan
terraform apply tfplan
```
