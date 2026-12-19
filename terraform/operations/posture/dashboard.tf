# Account-local dashboard. It uses existing metrics and alarms; no cross-account
# links or new metric series are created. Log widgets query only aggregate events.
resource "aws_cloudwatch_dashboard" "posture" {
  dashboard_name = "erritum-lz-posture-health"
  dashboard_body = jsonencode({
    start          = "-P7D"
    periodOverride = "inherit"
    widgets = [
      {
        type       = "text", x = 0, y = 0, width = 24, height = 3
        properties = { markdown = "# Daily posture checker\nAccount-local view. A scheduled heartbeat means the report completed, not that every check passed. Blank data is not a pass. Alarm state does not show whether alarm actions are enabled; open the alarm to check. Log queries incur scan charges." }
      },
      {
        type       = "alarm", x = 0, y = 3, width = 24, height = 4
        properties = { title = "Existing posture alarms", alarms = local.alarm_arns }
      },
      {
        type = "metric", x = 0, y = 7, width = 12, height = 6
        properties = {
          title   = "Scheduled reports (last datapoint time in legend)", region = var.primary_region,
          view    = "timeSeries", period = 3600, stat = "Sum"
          metrics = [["LandingZone/Posture", "ScheduledReport", "Checker", local.name, { label = "Scheduled report — last: $${LAST_TIME_RELATIVE}" }]]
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
        type = "log", x = 0, y = 13, width = 24, height = 7
        properties = {
          title = "Recent aggregate check results (no details or state)", region = var.primary_region, view = "table"
          query = "SOURCE '${local.log_group}' | filter event = 'posture_check_summary' | fields @timestamp, outcome, checked, passed, failed, unverified, unknown, actionable, trigger, check_duration_ms, request_id | sort @timestamp desc | limit 20"
        }
      }
    ]
  })
}
