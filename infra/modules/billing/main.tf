# Per-cell monthly budget, scoped to the cell's cost-allocation tag.
#
# This is an AWS Organizations linked account, so:
# - the tag key must be activated as a cost-allocation tag in the management
#   (payer) account; until then the filter matches nothing and reads $0.
# - anomaly detection is limited to the single AWS Services monitor, which
#   lives in modules/account-config (no tag-scoped per-cell monitors).

resource "aws_budgets_budget" "monthly" {
  name         = "${var.name}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  cost_filter {
    name   = "TagKeyValue"
    values = ["user:${var.cost_allocation_tag.key}$${var.cost_allocation_tag.value}"]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 80
    threshold_type            = "PERCENTAGE"
    notification_type         = "FORECASTED"
    subscriber_sns_topic_arns = [var.sns_topic_arn]
  }

  notification {
    comparison_operator       = "GREATER_THAN"
    threshold                 = 100
    threshold_type            = "PERCENTAGE"
    notification_type         = "ACTUAL"
    subscriber_sns_topic_arns = [var.sns_topic_arn]
  }

  tags = var.tags
}
