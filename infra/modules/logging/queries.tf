# Saved CloudWatch Logs Insights queries, listed under "Saved queries" in the
# console. The runtime and database modules already require the web, api and
# db groups, so this indexes them directly.

locals {
  group = { for k, g in aws_cloudwatch_log_group.tier : k => g.name }

  queries = {
    errors-all-tiers = {
      groups = values(local.group)
      query  = <<-EOT
        fields @timestamp, @log, @logStream, @message
        | filter @message like /(?i)(error|fatal|panic|exception|unhandled)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    # morgan "dev" lines from the web tier: GET / 200 971.433 ms - 257
    web-requests = {
      groups = [local.group["web"]]
      query  = <<-EOT
        parse @message /(?<method>GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS) (?<path>\S+) \S*?(?<status>[1-5]\d\d).*?(?<ms>[\d.]+) ms/
        | filter ispresent(status)
        | stats count(*) as requests, avg(ms) as avg_ms, pct(ms, 95) as p95_ms by path, status
        | sort requests desc
      EOT
    }

    api-errors = {
      groups = [local.group["api"]]
      query  = <<-EOT
        fields @timestamp, @logStream, @message
        | filter @message like /(?i)error/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    # log_min_duration_statement = 500 writes "duration: N ms" for slow SQL.
    postgres-slow-and-errors = {
      groups = [local.group["db"]]
      query  = <<-EOT
        fields @timestamp, @logStream, @message
        | filter @message like /duration:|ERROR:|FATAL:|PANIC:/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    backups = {
      groups = [local.group["db"]]
      query  = <<-EOT
        fields @timestamp, @message
        | filter @logStream like /pg-backup/
        | sort @timestamp desc
        | limit 50
      EOT
    }
  }
}

resource "aws_cloudwatch_query_definition" "this" {
  for_each = local.queries

  name            = "${var.name}/${each.key}"
  log_group_names = each.value.groups
  query_string    = each.value.query
}
