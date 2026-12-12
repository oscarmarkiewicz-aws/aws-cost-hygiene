output "sns_topic_arn" {
  description = "Topic that receives the report"
  value       = aws_sns_topic.report.arn
}

output "function_name" {
  description = "Lambda function name, used in aws lambda invoke"
  value       = aws_lambda_function.scanner.function_name
}

output "log_group_name" {
  description = "CloudWatch log group of the function"
  value       = aws_cloudwatch_log_group.function.name
}

output "schedule_name" {
  description = "EventBridge Scheduler schedule"
  value       = aws_scheduler_schedule.weekly.name
}

output "subscription_pending_confirmation" {
  description = "true while the email subscription waits for confirmation"
  value       = aws_sns_topic_subscription.email.pending_confirmation
}
