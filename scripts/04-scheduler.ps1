# EventBridge Scheduler: weekly run of the scanner, Monday 08:00 Warsaw time.
. "$PSScriptRoot\config.ps1"

Write-Step "Schedule $ScheduleName"
$target = Write-JsonFile 'scheduler-target.json' @"
{ "Arn": "$FunctionArn", "RoleArn": "$SchedulerRoleArn", "Input": "{}" }
"@
$common = @(
    '--name', $ScheduleName,
    '--schedule-expression', $ScheduleExpression,
    '--schedule-expression-timezone', $ScheduleTimezone,
    '--flexible-time-window', 'Mode=OFF',
    '--target', $target,
    '--state', 'ENABLED'
)

if (Test-Aws scheduler get-schedule --name $ScheduleName) {
    Invoke-Aws scheduler update-schedule @common | Out-Null
    Write-Host "    Exists, updated"
} else {
    # The scheduler role may need a few seconds after creation
    for ($i = 1; $i -le 6; $i++) {
        try { Invoke-Aws scheduler create-schedule @common | Out-Null; break }
        catch {
            if ($i -eq 6 -or $_.Exception.Message -notmatch 'role') { throw }
            Write-Host "    Role not ready yet, retrying in 10 s"
            Start-Sleep -Seconds 10
        }
    }
    Write-Host "    Created"
}

# Tags are supported on schedule groups only, not on single schedules
$s = Invoke-Aws scheduler get-schedule --name $ScheduleName `
    --query "[ScheduleExpression, ScheduleExpressionTimezone, FlexibleTimeWindow.Mode, State]" --output text
Write-Host "    Expression, timezone, flexible window, state: $($s -replace '\t', ', ')"
