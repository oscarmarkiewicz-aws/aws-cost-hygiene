# Lambda: zip src/, create the log group with retention first, then create or update the function.
. "$PSScriptRoot\config.ps1"

# ---------- Package ----------
Write-Step "Package src/"
$zip = Join-Path $BuildDir 'function.zip'
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $RepoRoot 'src\lambda_function.py') -DestinationPath $zip
Write-Host "    $([math]::Round((Get-Item $zip).Length / 1KB, 1)) KB (outside the repo)"

# ---------- Log group ----------
# Created before the function, so retention is set from the first log line
Write-Step "Log group $LogGroupName"
$found = Invoke-Aws logs describe-log-groups --log-group-name-prefix $LogGroupName `
    --query "logGroups[?logGroupName=='$LogGroupName'] | length(@)" --output text
if ($found -eq '0') {
    Invoke-Aws logs create-log-group --log-group-name $LogGroupName --tags "Project=$Project" | Out-Null
    Write-Host "    Created"
} else {
    Write-Host "    Exists"
}
Invoke-Aws logs put-retention-policy --log-group-name $LogGroupName --retention-in-days $LogRetentionDays | Out-Null
Write-Host "    Retention: $LogRetentionDays days"

# ---------- Function ----------
Write-Step "Lambda function $FunctionName"
$envFile = Write-JsonFile 'lambda-env.json' @"
{ "Variables": { "SNS_TOPIC_ARN": "$TopicArn", "SNAPSHOT_AGE_DAYS": "$SnapshotAgeDays", "REGIONS": "$ScanRegions" } }
"@
$zipArg = "fileb://$($zip -replace '\\', '/')"

if (Test-Aws lambda get-function --function-name $FunctionName) {
    Invoke-Aws lambda update-function-code --function-name $FunctionName --zip-file $zipArg | Out-Null
    Invoke-Aws lambda wait function-updated-v2 --function-name $FunctionName | Out-Null
    Invoke-Aws lambda update-function-configuration --function-name $FunctionName --runtime $Runtime --handler $Handler `
        --role $LambdaRoleArn --timeout $TimeoutSeconds --memory-size $MemoryMb --environment $envFile `
        --logging-config "LogFormat=Text,LogGroup=$LogGroupName" | Out-Null
    Write-Host "    Exists, code and configuration updated"
} else {
    # A new IAM role can take a few seconds before Lambda is allowed to assume it
    for ($i = 1; $i -le 6; $i++) {
        try {
            Invoke-Aws lambda create-function --function-name $FunctionName --runtime $Runtime --handler $Handler `
                --architectures $Architecture --role $LambdaRoleArn --timeout $TimeoutSeconds --memory-size $MemoryMb `
                --environment $envFile --logging-config "LogFormat=Text,LogGroup=$LogGroupName" `
                --zip-file $zipArg --tags "Project=$Project" | Out-Null
            break
        } catch {
            if ($i -eq 6 -or $_.Exception.Message -notmatch 'cannot be assumed') { throw }
            Write-Host "    Role not ready yet, retrying in 10 s"
            Start-Sleep -Seconds 10
        }
    }
    Write-Host "    Created"
}
Invoke-Aws lambda wait function-active-v2 --function-name $FunctionName | Out-Null
$cfg = Invoke-Aws lambda get-function-configuration --function-name $FunctionName `
    --query "[Runtime, Architectures[0], Timeout, MemorySize, State]" --output text
Write-Host "    Runtime, architecture, timeout, memory, state: $($cfg -replace '\s+', ', ')"
