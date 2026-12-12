# Manual test: invoke the function with an empty event and print the result.
. "$PSScriptRoot\config.ps1"

Write-Step "Invoke $FunctionName with {}"
$payload = Write-JsonFile 'test-event.json' '{}'
$outFile = Join-Path $BuildDir 'response.json'
$meta = Invoke-Aws lambda invoke --function-name $FunctionName --payload $payload `
    --cli-binary-format raw-in-base64-out --log-type Tail --cli-read-timeout 310 $outFile | ConvertFrom-Json

Write-Host "    Status code: $($meta.StatusCode)"
if ($meta.FunctionError) { Write-Host "    Function error: $($meta.FunctionError)" }

# Last lines of the execution log, including the REPORT line with duration and memory
$log = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($meta.LogResult))
$report = ($log -split "`n") | Where-Object { $_ -match '^REPORT' }
if ($report) { Write-Host "    $($report.Trim() -replace '\t', ' | ')" }

Write-Step "Response"
Get-Content $outFile -Raw
if ($meta.FunctionError) { exit 1 }
