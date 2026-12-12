# SNS topic for the report and an email subscription.
# Usage: .\scripts\01-sns.ps1 -Email you@example.com
param(
    [Parameter(Mandatory = $true)][string]$Email
)
. "$PSScriptRoot\config.ps1"

Write-Step "SNS topic $TopicName"
# create-topic is idempotent: it returns the existing topic if it is already there
$arn = Invoke-Aws sns create-topic --name $TopicName --tags "Key=Project,Value=$Project" --query TopicArn --output text
Invoke-Aws sns set-topic-attributes --topic-arn $arn --attribute-name DisplayName --attribute-value $TopicDisplayName | Out-Null
Write-Host "    Topic: $arn"

Write-Step "Email subscription"
$existing = Invoke-Aws sns list-subscriptions-by-topic --topic-arn $arn `
    --query "Subscriptions[?Protocol=='email' && Endpoint=='$Email'].SubscriptionArn | [0]" --output text
if ($existing -and $existing -ne 'None' -and $existing -ne 'PendingConfirmation') {
    Write-Host "    Already confirmed"
} elseif ($existing -eq 'PendingConfirmation') {
    # Subscribing again sends a new confirmation email
    Invoke-Aws sns subscribe --topic-arn $arn --protocol email --notification-endpoint $Email | Out-Null
    Write-Host "    Still PendingConfirmation, confirmation email sent again"
} else {
    Invoke-Aws sns subscribe --topic-arn $arn --protocol email --notification-endpoint $Email | Out-Null
    Write-Host "    Subscription created: PendingConfirmation (confirm the link in the email)"
}
