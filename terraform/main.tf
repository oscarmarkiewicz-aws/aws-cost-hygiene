data "aws_caller_identity" "current" {}

locals {
  function_name  = "cost-hygiene-scanner"
  log_group_name = "/aws/lambda/${local.function_name}"
}

# ---------- SNS ----------

resource "aws_sns_topic" "report" {
  name         = "cost-hygiene-report"
  display_name = "AWS Cost Hygiene"
}

# Stays PendingConfirmation until the link in the email is clicked
resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.report.arn
  protocol  = "email"
  endpoint  = var.report_email
}

# ---------- IAM: Lambda role ----------

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "cost-hygiene-lambda-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

# Same least-privilege policy as the console and CLI options, account ID filled in at plan time
resource "aws_iam_policy" "lambda" {
  name   = "cost-hygiene-lambda-policy"
  policy = replace(file("${path.module}/../iam/policy.json"), "<ACCOUNT_ID>", data.aws_caller_identity.current.account_id)
}

resource "aws_iam_role_policy_attachment" "lambda" {
  role       = aws_iam_role.lambda.name
  policy_arn = aws_iam_policy.lambda.arn
}

# ---------- Lambda ----------

data "archive_file" "function" {
  type        = "zip"
  source_file = "${path.module}/../src/lambda_function.py"
  output_path = "${path.module}/build/function.zip"
}

# Created before the function, so retention applies from the first log line
resource "aws_cloudwatch_log_group" "function" {
  name              = local.log_group_name
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "scanner" {
  function_name    = local.function_name
  role             = aws_iam_role.lambda.arn
  runtime          = "python3.15"
  handler          = "lambda_function.lambda_handler"
  architectures    = ["x86_64"]
  timeout          = 300
  memory_size      = 256
  filename         = data.archive_file.function.output_path
  source_code_hash = data.archive_file.function.output_base64sha256

  environment {
    variables = {
      SNS_TOPIC_ARN     = aws_sns_topic.report.arn
      SNAPSHOT_AGE_DAYS = tostring(var.snapshot_age_days)
      REGIONS           = var.scan_regions
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.function.name
  }

  depends_on = [
    aws_iam_role_policy_attachment.lambda,
    aws_cloudwatch_log_group.function,
  ]
}

# ---------- EventBridge Scheduler ----------

data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "cost-hygiene-scheduler-role"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json
}

# The scheduler can invoke only the scanner function
data "aws_iam_policy_document" "scheduler_invoke" {
  statement {
    actions   = ["lambda:InvokeFunction"]
    resources = [aws_lambda_function.scanner.arn, "${aws_lambda_function.scanner.arn}:*"]
  }
}

resource "aws_iam_role_policy" "scheduler" {
  name   = "cost-hygiene-scheduler-invoke"
  role   = aws_iam_role.scheduler.id
  policy = data.aws_iam_policy_document.scheduler_invoke.json
}

resource "aws_scheduler_schedule" "weekly" {
  name                         = "cost-hygiene-weekly"
  schedule_expression          = var.schedule_expression
  schedule_expression_timezone = var.schedule_timezone
  state                        = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.scanner.arn
    role_arn = aws_iam_role.scheduler.arn
    input    = jsonencode({})
  }

  depends_on = [aws_iam_role_policy.scheduler]
}
