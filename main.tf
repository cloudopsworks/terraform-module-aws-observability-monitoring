##
# (c) 2021-2026
#     Cloud Ops Works LLC - https://cloudops.works/
#     Find us on:
#       GitHub: https://github.com/cloudopsworks
#       WebSite: https://cloudops.works
#     Distributed Under Apache v2.0 License
#

locals {
  monitor_alarm_settings = {
    for name, item in local.alarm_rules : name => {
      comparison_operator = coalesce(try(item.monitor.comparison_operator, null), item.config.comparison_operator)
      evaluation_periods  = coalesce(try(item.monitor.evaluation_periods, null), item.config.evaluation_periods)
      datapoints_to_alarm = coalesce(try(item.monitor.datapoints_to_alarm, null), item.config.datapoints_to_alarm)
      period              = try(coalesce(try(item.monitor.period, null), try(item.config.period, null)), null)
      threshold           = coalesce(try(item.monitor.threshold, null), try(item.config.default_threshold, null))
      treat_missing_data  = coalesce(try(item.monitor.treat_missing_data, null), try(item.config.treat_missing_data, null), "missing")
    }
  }

  monitor_tags = {
    for name, item in local.alarm_rules : name => merge(
      local.all_tags,
      try(item.group.tags, {}),
      {
        "alarm-priority"       = tostring(item.monitor.priority)
        "observability-config" = item.config.name
        "service-name"         = item.group.service_name
        "service-key"          = item.service_key
      },
      item.monitor_group_name != null ? {
        "monitor-group" = item.monitor_group_name
      } : {}
    )
  }
}

resource "aws_cloudwatch_metric_alarm" "monitor" {
  for_each            = local.groups_map
  alarm_name          = each.value.monitor_name
  alarm_description   = each.value.rendered_description
  comparison_operator = local.monitor_alarm_settings[each.key].comparison_operator
  evaluation_periods  = local.monitor_alarm_settings[each.key].evaluation_periods
  datapoints_to_alarm = local.monitor_alarm_settings[each.key].datapoints_to_alarm
  period              = length(try(each.value.rendered_metric_query, {})) == 0 ? local.monitor_alarm_settings[each.key].period : null
  metric_name         = contains(keys(local.count_monitors), each.value.monitor_id) ? one(aws_cloudwatch_log_metric_filter.monitor[each.value.monitor_id].metric_transformation).name : try(each.value.config.metric_name, null)
  statistic = contains(keys(local.count_monitors), each.value.monitor_id) ? "Sum" : length(try(each.value.rendered_metric_query, {})) == 0 ? try(
    startswith(lower(coalesce(try(each.value.monitor.statistic, null), try(each.value.config.statistic, null))), "p") ? null : coalesce(try(each.value.monitor.statistic, null), try(each.value.config.statistic, null)),
    null
  ) : null
  extended_statistic = !contains(keys(local.count_monitors), each.value.monitor_id) && length(try(each.value.rendered_metric_query, {})) == 0 ? try(
    startswith(lower(coalesce(try(each.value.monitor.statistic, null), try(each.value.config.statistic, null))), "p") ? coalesce(try(each.value.monitor.statistic, null), try(each.value.config.statistic, null)) : null,
    null
  ) : null
  namespace                             = contains(keys(local.count_monitors), each.value.monitor_id) ? one(aws_cloudwatch_log_metric_filter.monitor[each.value.monitor_id].metric_transformation).namespace : try(each.value.config.namespace, null)
  threshold                             = local.monitor_alarm_settings[each.key].threshold
  threshold_metric_id                   = try(each.value.config.threshold_metric_id, null)
  unit                                  = contains(keys(local.count_monitors), each.value.monitor_id) ? "Count" : length(try(each.value.rendered_metric_query, {})) == 0 ? try(coalesce(try(each.value.monitor.unit, null), try(each.value.config.unit, null)), null) : null
  treat_missing_data                    = local.monitor_alarm_settings[each.key].treat_missing_data
  evaluate_low_sample_count_percentiles = try(each.value.config.evaluate_low_sample, null)
  actions_enabled                       = (length(local.alarm_actions) + length(local.ok_actions)) > 0
  alarm_actions                         = local.alarm_actions
  ok_actions                            = local.ok_actions
  dimensions                            = length(each.value.rendered_dimensions) > 0 ? each.value.rendered_dimensions : null

  dynamic "metric_query" {
    for_each = each.value.rendered_metric_query
    content {
      id          = metric_query.key
      account_id  = try(each.value.monitor.account_id, null)
      expression  = try(metric_query.value.expression, null)
      label       = try(metric_query.value.label, null)
      return_data = try(metric_query.value.return_data, null)
      period      = try(metric_query.value.metric, null) == null ? coalesce(try(each.value.monitor.period, null), try(metric_query.value.period, null)) : null

      dynamic "metric" {
        for_each = try(metric_query.value.metric, null) != null ? [metric_query.value.metric] : []
        content {
          metric_name = metric.value.metric_name
          namespace   = metric.value.namespace
          period      = coalesce(try(each.value.monitor.period, null), try(metric.value.period, null))
          stat        = coalesce(try(each.value.monitor.statistic, null), metric.value.statistic)
          unit        = try(coalesce(try(each.value.monitor.unit, null), try(metric.value.unit, null)), null)
          dimensions  = length(try(metric.value.dimensions, {})) > 0 ? metric.value.dimensions : null
        }
      }
    }
  }

  tags = local.monitor_tags[each.key]

  lifecycle {
    precondition {
      condition     = length(local.unknown_catalog_placeholders) == 0
      error_message = "Unsupported observability-config.yaml placeholder(s): ${join(", ", tolist(local.unknown_catalog_placeholders))}."
    }
  }
}

data "aws_sns_topic" "sns" {
  for_each = {
    for target in local.alarm_targets : target.name => target
    if target.type == "sns"
  }
  name = each.value.name
}

data "aws_lambda_function" "lambda" {
  for_each = {
    for target in local.alarm_targets : target.name => target
    if target.type == "lambda"
  }
  function_name = each.value.name
}
