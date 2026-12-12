# Shared settings and helpers, dot-sourced by every script.
# Same resource names as the console deployment (Option A).

$ErrorActionPreference = 'Stop'

$Region  = 'eu-west-3'
$AwsProfile = 'default'
$Project = 'aws-cost-hygiene'

# SNS
$TopicName        = 'cost-hygiene-report'
$TopicDisplayName = 'AWS Cost Hygiene'

# IAM
$LambdaRoleName      = 'cost-hygiene-lambda-role'
$LambdaPolicyName    = 'cost-hygiene-lambda-policy'
$SchedulerRoleName   = 'cost-hygiene-scheduler-role'
$SchedulerPolicyName = 'cost-hygiene-scheduler-invoke'

# Lambda
$FunctionName     = 'cost-hygiene-scanner'
$Runtime          = 'python3.15'
$Handler          = 'lambda_function.lambda_handler'
$Architecture     = 'x86_64'
$TimeoutSeconds   = 300
$MemoryMb         = 256
$SnapshotAgeDays  = 30
$ScanRegions      = 'all'
$LogGroupName     = "/aws/lambda/$FunctionName"
$LogRetentionDays = 30

# EventBridge Scheduler
$ScheduleName       = 'cost-hygiene-weekly'
$ScheduleExpression = 'cron(0 8 ? * MON *)'
$ScheduleTimezone   = 'Europe/Warsaw'

# Paths: build files (zip, JSON documents) go to a temp folder outside the repo
$RepoRoot = Split-Path $PSScriptRoot -Parent
$BuildDir = Join-Path $env:TEMP 'aws-cost-hygiene-build'
New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null

$env:AWS_PROFILE        = $AwsProfile
$env:AWS_DEFAULT_REGION = $Region
$env:AWS_PAGER          = ''

# Runs the AWS CLI, returns its output, throws on a non-zero exit code
function Invoke-Aws {
    $ErrorActionPreference = 'Continue'
    $out  = & aws @args 2>&1
    $code = $LASTEXITCODE
    $text = ($out | ForEach-Object { "$_" } | Where-Object { $_ -and $_ -ne 'System.Management.Automation.RemoteException' }) -join "`n"
    if ($code -ne 0) { throw "aws $($args[0]) $($args[1]) failed: $text" }
    return $text
}

# Returns $true if the AWS CLI call succeeds (used for "does it exist" checks)
function Test-Aws {
    $ErrorActionPreference = 'Continue'
    & aws @args *> $null
    return ($LASTEXITCODE -eq 0)
}

# Writes UTF-8 without BOM, so the AWS CLI can read it with file://
function Write-JsonFile([string]$Name, [string]$Json) {
    $path = Join-Path $BuildDir $Name
    [System.IO.File]::WriteAllText($path, $Json, (New-Object System.Text.UTF8Encoding($false)))
    return "file://$($path -replace '\\', '/')"
}

function Write-Step([string]$Text) { Write-Host "==> $Text" -ForegroundColor Cyan }

# Account ID and ARNs are resolved at runtime, nothing is hardcoded
$AccountId          = Invoke-Aws sts get-caller-identity --query Account --output text
$TopicArn           = "arn:aws:sns:${Region}:${AccountId}:$TopicName"
$LambdaPolicyArn    = "arn:aws:iam::${AccountId}:policy/$LambdaPolicyName"
$LambdaRoleArn      = "arn:aws:iam::${AccountId}:role/$LambdaRoleName"
$SchedulerRoleArn   = "arn:aws:iam::${AccountId}:role/$SchedulerRoleName"
$FunctionArn        = "arn:aws:lambda:${Region}:${AccountId}:function:$FunctionName"
