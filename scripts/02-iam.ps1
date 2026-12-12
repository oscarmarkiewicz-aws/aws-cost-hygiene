# IAM: Lambda role with the least-privilege policy from iam/policy.json,
# and a scheduler role that can invoke only the scanner function.
. "$PSScriptRoot\config.ps1"

$tags = "Key=Project,Value=$Project"

# ---------- Lambda role ----------
Write-Step "IAM role $LambdaRoleName"
$lambdaTrust = Write-JsonFile 'lambda-trust.json' @'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "lambda.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
'@
if (Test-Aws iam get-role --role-name $LambdaRoleName) {
    Invoke-Aws iam update-assume-role-policy --role-name $LambdaRoleName --policy-document $lambdaTrust | Out-Null
    Write-Host "    Exists, trust policy updated"
} else {
    Invoke-Aws iam create-role --role-name $LambdaRoleName --assume-role-policy-document $lambdaTrust --tags $tags | Out-Null
    Write-Host "    Created"
}

# iam/policy.json contains the placeholder <ACCOUNT_ID>; it is replaced in a temp copy, the repo file is not changed
Write-Step "IAM policy $LambdaPolicyName (from iam/policy.json)"
$policyJson = (Get-Content (Join-Path $RepoRoot 'iam\policy.json') -Raw).Replace('<ACCOUNT_ID>', $AccountId)
$policyFile = Write-JsonFile 'lambda-policy.json' $policyJson
if (Test-Aws iam get-policy --policy-arn $LambdaPolicyArn) {
    # A managed policy keeps at most 5 versions: remove the oldest non-default one first
    $versions = Invoke-Aws iam list-policy-versions --policy-arn $LambdaPolicyArn `
        --query "Versions[?IsDefaultVersion==``false``].VersionId" --output text
    $old = @($versions -split '\s+' | Where-Object { $_ })
    if ($old.Count -ge 4) { Invoke-Aws iam delete-policy-version --policy-arn $LambdaPolicyArn --version-id $old[-1] | Out-Null }
    Invoke-Aws iam create-policy-version --policy-arn $LambdaPolicyArn --policy-document $policyFile --set-as-default | Out-Null
    Write-Host "    Exists, new default version created"
} else {
    Invoke-Aws iam create-policy --policy-name $LambdaPolicyName --policy-document $policyFile --tags $tags | Out-Null
    Write-Host "    Created"
}
Invoke-Aws iam attach-role-policy --role-name $LambdaRoleName --policy-arn $LambdaPolicyArn | Out-Null
Write-Host "    Attached to $LambdaRoleName"

# ---------- Scheduler role ----------
Write-Step "IAM role $SchedulerRoleName"
$schedulerTrust = Write-JsonFile 'scheduler-trust.json' @"
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "scheduler.amazonaws.com" },
    "Action": "sts:AssumeRole",
    "Condition": { "StringEquals": { "aws:SourceAccount": "$AccountId" } }
  }]
}
"@
if (Test-Aws iam get-role --role-name $SchedulerRoleName) {
    Invoke-Aws iam update-assume-role-policy --role-name $SchedulerRoleName --policy-document $schedulerTrust | Out-Null
    Write-Host "    Exists, trust policy updated"
} else {
    Invoke-Aws iam create-role --role-name $SchedulerRoleName --assume-role-policy-document $schedulerTrust --tags $tags | Out-Null
    Write-Host "    Created"
}

# Inline policy: invoke only the scanner function
$invokePolicy = Write-JsonFile 'scheduler-policy.json' @"
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "lambda:InvokeFunction",
    "Resource": ["$FunctionArn", "${FunctionArn}:*"]
  }]
}
"@
Invoke-Aws iam put-role-policy --role-name $SchedulerRoleName --policy-name $SchedulerPolicyName --policy-document $invokePolicy | Out-Null
Write-Host "    Inline policy ${SchedulerPolicyName}: lambda:InvokeFunction on $FunctionName only"
