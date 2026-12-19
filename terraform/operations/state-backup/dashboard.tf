# This dashboard stays in the log-archive account and does not read state.
resource "aws_cloudwatch_dashboard" "backup" {
  dashboard_name = "erritum-lz-state-backup-health"
  dashboard_body = jsonencode({
    start          = "-P7D"
    periodOverride = "inherit"
    widgets = [
      {
        type       = "text", x = 0, y = 0, width = 24, height = 3
        properties = { markdown = "# Independent state backup\nScheduled success is emitted only after every configured workspace succeeds. Partial results appear below, never as full success. Missing data is not a pass. Alarm state does not show whether actions are muted; open the alarm to check. Log queries incur scan charges." }
      },
      {
        type       = "alarm", x = 0, y = 3, width = 24, height = 4
        properties = { title = "Existing backup alarms", alarms = local.alarm_arns }
      },
      {
        type = "metric", x = 0, y = 7, width = 12, height = 6
        properties = {
          title   = "Complete scheduled backups (last datapoint time in legend)", region = var.primary_region,
          view    = "timeSeries", period = 3600, stat = "Sum"
          metrics = [["LandingZone/StateBackup", "ScheduledSuccess", "Backup", local.name, { label = "All-workspace success — last: $${LAST_TIME_RELATIVE}" }]]
        }
      },
      {
        type = "metric", x = 12, y = 7, width = 12, height = 6
        properties = {
          title = "Lambda invocations, errors and throttles", region = var.primary_region,
          view  = "timeSeries", period = 3600, stat = "Sum"
          metrics = [
            ["AWS/Lambda", "Invocations", "FunctionName", local.name],
            ["AWS/Lambda", "Errors", "FunctionName", local.name],
            ["AWS/Lambda", "Throttles", "FunctionName", local.name]
          ]
        }
      },
      {
        type = "metric", x = 0, y = 13, width = 24, height = 5
        properties = {
          title   = "Failure queue: visible messages", region = var.primary_region,
          view    = "timeSeries", period = 3600, stat = "Maximum"
          metrics = [["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", "${local.name}-failures"]]
        }
      },
      {
        type = "log", x = 0, y = 18, width = 24, height = 7
        properties = {
          title = "Recent backup counts (partial results are not success)", region = var.primary_region, view = "table"
          query = "SOURCE '${local.log_group}' | filter event = 'state_backup_summary' | fields @timestamp, outcome, expected, succeeded, failed, failure_categories, trigger, duration_ms, request_id | sort @timestamp desc | limit 20"
        }
      }
    ]
  })
}
