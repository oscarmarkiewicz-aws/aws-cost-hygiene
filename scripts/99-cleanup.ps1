# Deletes the whole stack in reverse order of creation. Safe to run more than once.
. "$PSScriptRoot\config.ps1"

function Remove-IfExists([string]$Label, [scriptblock]$Exists, [scriptblock]$Delete) {
    if (& $Exists) { & $Delete; Write-Host "    Deleted: $Label" }
    else { Write-Host "    Not found: $Label" }
}

Write-Step "EventBridge Scheduler"
Remove-IfExists "schedule $ScheduleName" { Test-Aws scheduler get-schedule --name $ScheduleName } {
    Invoke-Aws scheduler delete-schedule --name $ScheduleName | Out-Null
}

Write-Step "IAM scheduler role"
Remove-IfExists "role $SchedulerRoleName" { Test-Aws iam get-role --role-name $SchedulerRoleName } {
    $inline = Invoke-Aws iam list-role-policies --role-name $SchedulerRoleName --query PolicyNames --output text
    foreach ($p in ($inline -split '\s+' | Where-Object { $_ })) {
        Invoke-Aws iam delete-role-policy --role-name $SchedulerRoleName --policy-name $p | Out-Null
    }
    Invoke-Aws iam delete-role --role-name $SchedulerRoleName | Out-Null
}

Write-Step "Lambda"
Remove-IfExists "function $FunctionName" { Test-Aws lambda get-function --function-name $FunctionName } {
    Invoke-Aws lambda delete-function --function-name $FunctionName | Out-Null
}

Write-Step "CloudWatch Logs"
Remove-IfExists "log group $LogGroupName" {
    (Invoke-Aws logs describe-log-groups --log-group-name-prefix $LogGroupName `
        --query "logGroups[?logGroupName=='$LogGroupName'] | length(@)" --output text) -ne '0'
} {
    Invoke-Aws logs delete-log-group --log-group-name $LogGroupName | Out-Null
}

Write-Step "IAM Lambda role and policy"
Remove-IfExists "role $LambdaRoleName" { Test-Aws iam get-role --role-name $LambdaRoleName } {
    if (Test-Aws iam get-policy --policy-arn $LambdaPolicyArn) {
        Invoke-Aws iam detach-role-policy --role-name $LambdaRoleName --policy-arn $LambdaPolicyArn | Out-Null
    }
    Invoke-Aws iam delete-role --role-name $LambdaRoleName | Out-Null
}
Remove-IfExists "policy $LambdaPolicyName" { Test-Aws iam get-policy --policy-arn $LambdaPolicyArn } {
    $old = Invoke-Aws iam list-policy-versions --policy-arn $LambdaPolicyArn `
        --query "Versions[?IsDefaultVersion==``false``].VersionId" --output text
    foreach ($v in ($old -split '\s+' | Where-Object { $_ })) {
        Invoke-Aws iam delete-policy-version --policy-arn $LambdaPolicyArn --version-id $v | Out-Null
    }
    Invoke-Aws iam delete-policy --policy-arn $LambdaPolicyArn | Out-Null
}

Write-Step "SNS"
Remove-IfExists "topic $TopicName and its subscriptions" { Test-Aws sns get-topic-attributes --topic-arn $TopicArn } {
    $subs = Invoke-Aws sns list-subscriptions-by-topic --topic-arn $TopicArn --query "Subscriptions[].SubscriptionArn" --output text
    foreach ($s in ($subs -split '\s+' | Where-Object { $_ -like 'arn:*' })) {
        Invoke-Aws sns unsubscribe --subscription-arn $s | Out-Null
    }
    Invoke-Aws sns delete-topic --topic-arn $TopicArn | Out-Null
}

# Build files in the temp folder
if (Test-Path $BuildDir) { Remove-Item $BuildDir -Recurse -Force }
Write-Step "Cleanup complete"
