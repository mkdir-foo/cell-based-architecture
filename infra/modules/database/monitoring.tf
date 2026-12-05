# Instance failure handling + the signals worth paging on. All alarms publish
# to the shared alerts topic; incident tooling subscribes there.

locals {
  instance_dim = { InstanceId = aws_instance.db.id }
}

# Hardware/host failure: AWS moves the instance (same ID, IP, volumes).
resource "aws_cloudwatch_metric_alarm" "system_status" {
  alarm_name          = "${var.name}-postgres-system-status"
  alarm_description   = "EC2 system status check failed: auto-recover"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed_System"
  dimensions          = local.instance_dim
  statistic           = "Maximum"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  period              = 60
  evaluation_periods  = 2
  treat_missing_data  = "missing"

  alarm_actions = [
    "arn:${local.partition}:automate:${local.region}:ec2:recover",
    var.alert_topic_arn,
  ]
  ok_actions = [var.alert_topic_arn]

  tags = var.tags
}

# OS hang: reboot, then tell a human.
resource "aws_cloudwatch_metric_alarm" "instance_status" {
  alarm_name          = "${var.name}-postgres-instance-status"
  alarm_description   = "EC2 instance status check failed: reboot"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed_Instance"
  dimensions          = local.instance_dim
  statistic           = "Maximum"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  period              = 60
  evaluation_periods  = 3
  treat_missing_data  = "missing"

  alarm_actions = [
    "arn:${local.partition}:automate:${local.region}:ec2:reboot",
    var.alert_topic_arn,
  ]
  ok_actions = [var.alert_topic_arn]

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "cpu" {
  alarm_name          = "${var.name}-postgres-cpu-high"
  alarm_description   = "CPU above 80% for 15 minutes"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = local.instance_dim
  statistic           = "Average"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 80
  period              = 300
  evaluation_periods  = 3

  alarm_actions = [var.alert_topic_arn]
  ok_actions    = [var.alert_topic_arn]

  tags = var.tags
}

# CPU credits exhausted on burstable (t4g) hosts looks like a slow database.
resource "aws_cloudwatch_metric_alarm" "cpu_credits" {
  alarm_name          = "${var.name}-postgres-cpu-credits-low"
  alarm_description   = "Burst credit balance nearly exhausted"
  namespace           = "AWS/EC2"
  metric_name         = "CPUCreditBalance"
  dimensions          = local.instance_dim
  statistic           = "Minimum"
  comparison_operator = "LessThanThreshold"
  threshold           = 30
  period              = 300
  evaluation_periods  = 3
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  tags = var.tags
}

# Metrics below come from the CloudWatch agent (CWAgent namespace).
resource "aws_cloudwatch_metric_alarm" "disk" {
  alarm_name          = "${var.name}-postgres-data-disk-high"
  alarm_description   = "Data volume above 80% used"
  namespace           = "CWAgent"
  metric_name         = "disk_used_percent"
  dimensions          = merge(local.instance_dim, { path = local.data_mount, fstype = "xfs" })
  statistic           = "Maximum"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 80
  period              = 300
  evaluation_periods  = 2
  treat_missing_data  = "breaching"

  alarm_actions = [var.alert_topic_arn]
  ok_actions    = [var.alert_topic_arn]

  tags = var.tags
}

resource "aws_cloudwatch_metric_alarm" "memory" {
  alarm_name          = "${var.name}-postgres-memory-high"
  alarm_description   = "Memory above 90% used for 15 minutes"
  namespace           = "CWAgent"
  metric_name         = "mem_used_percent"
  dimensions          = local.instance_dim
  statistic           = "Average"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 90
  period              = 300
  evaluation_periods  = 3
  treat_missing_data  = "breaching"

  alarm_actions = [var.alert_topic_arn]

  tags = var.tags
}

# pg-backup.sh logs "dump uploaded" after both files reach S3, and the
# CloudWatch agent ships that line. No such line for 26 hours means the timer,
# the dump, or the upload failed.
resource "aws_cloudwatch_log_metric_filter" "pg_dump_uploaded" {
  name           = "${var.name}-pg-dump-uploaded"
  log_group_name = var.log_group_name
  pattern        = "\"dump uploaded\""

  metric_transformation {
    name      = "PgDumpUploaded"
    namespace = "${var.project}/Database"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "pg_dump_missing" {
  alarm_name          = "${var.name}-pg-dump-missing"
  alarm_description   = "No nightly pg_dump reached S3 in 26 hours"
  namespace           = "${var.project}/Database"
  metric_name         = "PgDumpUploaded"
  statistic           = "Sum"
  comparison_operator = "LessThanThreshold"
  threshold           = 1
  period              = 3600
  evaluation_periods  = 26
  treat_missing_data  = "breaching"

  alarm_actions = [var.alert_topic_arn]
  ok_actions    = [var.alert_topic_arn]

  depends_on = [aws_cloudwatch_log_metric_filter.pg_dump_uploaded]

  tags = var.tags
}

# Postgres ERROR/FATAL/PANIC lines, from the centralized log group.
resource "aws_cloudwatch_log_metric_filter" "pg_errors" {
  name           = "${var.name}-postgres-errors"
  log_group_name = var.log_group_name
  pattern        = "?\" ERROR:\" ?\" FATAL:\" ?\" PANIC:\""

  metric_transformation {
    name          = "PostgresErrors"
    namespace     = "${var.project}/Database"
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "pg_errors" {
  alarm_name          = "${var.name}-postgres-errors"
  alarm_description   = "Postgres logged more than 20 errors in 5 minutes"
  namespace           = "${var.project}/Database"
  metric_name         = "PostgresErrors"
  statistic           = "Sum"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 20
  period              = 300
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [var.alert_topic_arn]

  depends_on = [aws_cloudwatch_log_metric_filter.pg_errors]

  tags = var.tags
}
