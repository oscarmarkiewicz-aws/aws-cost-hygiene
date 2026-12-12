variable "region" {
  description = "Region of the stack (the scan itself covers all enabled regions)"
  type        = string
  default     = "eu-west-3"
}

variable "report_email" {
  description = "Email address subscribed to the report, passed with -var on the command line"
  type        = string
  sensitive   = true
}

variable "snapshot_age_days" {
  description = "Age threshold for the old snapshots check"
  type        = number
  default     = 30
}

variable "scan_regions" {
  description = "all or a comma-separated list of regions"
  type        = string
  default     = "all"
}

variable "schedule_expression" {
  description = "When the scan runs"
  type        = string
  default     = "cron(0 8 ? * MON *)"
}

variable "schedule_timezone" {
  description = "Time zone of the schedule expression"
  type        = string
  default     = "Europe/Warsaw"
}

variable "log_retention_days" {
  description = "Retention of the function's log group"
  type        = number
  default     = 30
}
