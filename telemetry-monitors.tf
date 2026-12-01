##
# (c) 2021-2026
#     Cloud Ops Works LLC - https://cloudops.works/
#     Find us on:
#       GitHub: https://github.com/cloudopsworks
#       WebSite: https://cloudops.works
#     Distributed Under Apache v2.0 License
#

locals {
  telemetry_monitors = {
    for item in local.monitor_instances : item.monitor_id => item
    if length(item.monitor.telemetry_sources) > 0 || try(item.monitor.inherited_source, null) != null
  }
  insights_monitors = {
    for key, item in local.telemetry_monitors : key => item
    if contains(item.monitor.telemetry_sources, "insights_query") || try(item.monitor.inherited_source, null) == "insights_query"
  }
  count_monitors = {
    for name, item in local.telemetry_monitors : name => item
    if !contains(keys(local.insights_monitors), name)
  }

  telemetry_defaults = {
    comparison_operator = "GreaterThanOrEqualToThreshold"
    default_threshold   = 1
    period              = 60
    evaluation_periods  = 1
    datapoints_to_alarm = 1
    treat_missing_data  = "notBreaching"
  }

  telemetry_source_valid = {
    for name, item in local.telemetry_monitors : name => (
      length(item.monitor.telemetry_sources) == 1 &&
      alltrue([for source in item.monitor.telemetry_sources : can(merge(item.monitor[source]))]) &&
      (try(item.monitor.inherited_source, null) == null || contains(item.monitor.telemetry_sources, item.monitor.inherited_source)) &&
      item.monitor.catalog_target == null &&
      try(item.monitor.metric, null) == null &&
      try(length(item.monitor.metric_query), 0) == 0
    )
  }

  telemetry_service_placeholder = "{service_name}"
  log_group_name_pattern        = "^[._/#A-Za-z0-9-]{1,512}$"
  query_log_group_arn_pattern   = "^arn:[^:]+:logs:[^:]+:[0-9]{12}:log-group:[._/#A-Za-z0-9-]{1,512}$"
  telemetry_identity_fields = {
    service     = "$.attributes.['aws.local.service']"
    environment = "$.attributes.['aws.local.environment']"
    operation   = "$.attributes.['aws.local.operation']"
  }
  span_identity = {
    for name, item in local.count_monitors : name => {
      service = coalesce(try(item.group.app_signals.service, null), item.group.service_name)
      environment = try(coalesce(
        try(item.group.app_signals.environment, null),
        try(item.group.type == "eks" ? format("eks:%s/%s", item.group.cluster_name, item.group.namespace) : null, null),
        item.group.type == "lambda" ? "lambda:default" : null
      ), null)
      operation = try(item.monitor.span_filter.operation, null)
      status    = try(item.monitor.span_filter.status, null)
    }
    if contains(item.monitor.telemetry_sources, "span_filter")
  }
  span_patterns = {
    for name, span in local.span_identity : name => format("{ %s }", join(" && ", compact([
      format("(%s = %s)", local.telemetry_identity_fields.service, jsonencode(span.service)),
      format("(%s = %s)", local.telemetry_identity_fields.environment, jsonencode(span.environment)),
      span.operation != null ? format("(%s = %s)", local.telemetry_identity_fields.operation, jsonencode(span.operation)) : "",
      span.status != null ? format("($.status.code = %s)", jsonencode(span.status)) : ""
    ])))
  }
  log_patterns = {
    for key, item in local.count_monitors : key => try(format("%s", item.monitor.log_filter.pattern), "")
  }
  log_service_fields = {
    for key, item in local.telemetry_monitors : key => try(item.monitor.log_filter.service_field, item.monitor.insights_query.service_field, null)
  }
  filter_sources = {
    for key, item in local.count_monitors : key => {
      log_group_name = contains(keys(local.span_identity), key) ? "aws/spans" : replace(
        try(coalesce(item.monitor.log_filter.log_group_name, " "), " "),
        local.telemetry_service_placeholder,
        item.group.service_name
      )
      pattern = contains(keys(local.span_patterns), key) ? local.span_patterns[key] : (
        local.log_service_fields[key] == null ? local.log_patterns[key] : format("{ %s }", join(" && ", compact([
          format("($.%s = %s)", local.log_service_fields[key], jsonencode(item.group.service_name)),
          trimspace(local.log_patterns[key]) == "" ? "" : format("(%s)", trimspace(trimsuffix(trimprefix(trimspace(local.log_patterns[key]), "{"), "}")))
        ])))
      )
    }
  }
  filter_metrics = {
    for name, item in local.count_monitors : name => {
      namespace = "CloudOpsWorks/Observability"
      name = format(
        "Matches-%s-%s",
        substr(replace("${item.group.service_name}-${item.monitor_key}", "/[^A-Za-z0-9_-]/", "-"), 0, 120),
        sha1(jsonencode([local.system_name, name]))
      )
    }
  }

  insights_sources = {
    for key, item in local.insights_monitors : key => {
      log_group_identifiers = [
        for group in try(coalesce(item.monitor.insights_query.log_group_identifiers, []), []) :
        replace(group, local.telemetry_service_placeholder, item.group.service_name)
      ]
      query_string = join(" | ", compact([
        local.log_service_fields[key] == null ? "" : format("filter %s = %s", local.log_service_fields[key], jsonencode(item.group.service_name)),
        try(trimspace(item.monitor.insights_query.query_string), "")
      ]))
      role_arn      = try(coalesce(item.monitor.insights_query.scheduled_query_role_arn, " "), " ")
      aggregation   = try(coalesce(item.monitor.insights_query.aggregation_expression, "count(*)"), "count(*)")
      delay_seconds = coalesce(try(item.monitor.insights_query.ingestion_delay_seconds, null), 0)
    }
  }

  # Normalize group name and ARN references for scope checks across members of one rule.
  local_log_group_scope = format("%s:%s", data.aws_region.current.region, try(data.aws_caller_identity.telemetry[0].account_id, "local"))
  insights_group_scopes = {
    for key, query in local.insights_sources : key => [
      for group in query.log_group_identifiers : startswith(group, "arn:") ? try(
        join(":", slice(split(":", group), 3, 7)),
        group
      ) : format("%s:log-group:%s", local.local_log_group_scope, group)
    ]
  }
  telemetry_scopes = {
    for key, item in local.telemetry_monitors : key => {
      groups = try(local.insights_group_scopes[key], [local.filter_sources[key].log_group_name])
      field  = contains(keys(local.span_identity), key) ? "aws.local.service+environment" : local.log_service_fields[key]
      value = contains(keys(local.span_identity), key) ? jsonencode([
        local.span_identity[key].service, local.span_identity[key].environment
      ]) : item.group.service_name
    }
  }
  telemetry_scope_valid = {
    for key, item in local.telemetry_monitors : key => alltrue([
      for other_key, other in local.telemetry_monitors :
      length(setintersection(local.telemetry_scopes[key].groups, local.telemetry_scopes[other_key].groups)) == 0 || (
        local.telemetry_scopes[key].field != null &&
        local.telemetry_scopes[key].field == local.telemetry_scopes[other_key].field &&
        local.telemetry_scopes[key].value != local.telemetry_scopes[other_key].value
      )
      if key != other_key && item.monitor_group_name == other.monitor_group_name && item.monitor_key == other.monitor_key &&
      try(item.monitor.inherited_source, null) != null && try(item.monitor.inherited_source == other.monitor.inherited_source, false)
    ])
  }
  telemetry_field_valid = {
    for key, item in local.telemetry_monitors : key => (
      local.log_service_fields[key] == null || (
        can(regex("^[A-Za-z_][A-Za-z0-9_]*$", local.log_service_fields[key])) &&
        can(regex("^[A-Za-z0-9._:/-]+$", item.group.service_name))
      )
    )
  }
  telemetry_placeholder_valid = {
    for key, item in local.telemetry_monitors : key => (
      length(regexall("[{]service_name[}]", jsonencode([
        try(item.monitor.log_filter.pattern, null), try(item.monitor.insights_query.query_string, null)
      ]))) == 0 &&
      (length(regexall("[{]service_name[}]", jsonencode([
        try(item.monitor.log_filter.log_group_name, null), try(item.monitor.insights_query.log_group_identifiers, null)
      ]))) == 0 || can(regex("^[A-Za-z0-9._:/-]+$", item.group.service_name)))
    )
  }
  telemetry_local_target = {
    for name, item in local.telemetry_monitors : name => (
      try(item.group.region, null) == null || item.group.region == data.aws_region.current.region
      ) && (
      try(item.group.account_id, null) == null || try(item.group.account_id == data.aws_caller_identity.telemetry[0].account_id, false)
    )
  }
}

data "aws_caller_identity" "telemetry" {
  count = length(local.telemetry_monitors) > 0 ? 1 : 0
}

resource "aws_cloudwatch_log_metric_filter" "monitor" {
  for_each       = local.count_monitors
  name           = local.filter_metrics[each.key].name
  log_group_name = local.filter_sources[each.key].log_group_name
  pattern        = local.filter_sources[each.key].pattern

  metric_transformation {
    namespace     = local.filter_metrics[each.key].namespace
    name          = local.filter_metrics[each.key].name
    value         = "1"
    default_value = "0"
    unit          = "Count"
  }

  lifecycle {
    precondition {
      condition     = local.telemetry_source_valid[each.key]
      error_message = "A telemetry monitor must select one log_filter, span_filter, or insights_query source without a preset, metric, or metric_query."
    }
    precondition {
      condition     = local.telemetry_scope_valid[each.key] && local.telemetry_placeholder_valid[each.key] && local.telemetry_field_valid[each.key]
      error_message = "Inherited rules sharing a log group must distinguish members by service and environment for spans, or by the same service_field containing distinct service names for logs. Use a simple service_field and place {service_name} only in log group names."
    }
    precondition {
      condition     = local.telemetry_local_target[each.key]
      error_message = "Telemetry monitors must use the module's AWS provider account and Region."
    }
    precondition {
      condition = (
        coalesce(try(each.value.monitor.period, null), each.value.config.period) >= 60 &&
        coalesce(try(each.value.monitor.period, null), each.value.config.period) % 60 == 0
      )
      error_message = "A log or span filter monitor must use a period of at least 60 seconds in whole-minute increments."
    }
    precondition {
      condition = length(local.filter_sources[each.key].pattern) <= 1024 && (contains(each.value.monitor.telemetry_sources, "span_filter") ? try(
        try(each.value.group.app_signals.enabled, true) &&
        alltrue([
          for part in [local.span_identity[each.key].service, local.span_identity[each.key].environment] :
          can(regex("^[A-Za-z0-9._:/-]+$", part))
        ]) &&
        (local.span_identity[each.key].operation == null || can(regex("^[A-Za-z0-9._:/ {}(),?=+-]+$", local.span_identity[each.key].operation))) &&
        (local.span_identity[each.key].status == null || contains(["ERROR", "OK", "UNSET"], local.span_identity[each.key].status)),
        false
        ) : (
        can(regex(local.log_group_name_pattern, local.filter_sources[each.key].log_group_name)) &&
        try(each.value.monitor.log_filter.pattern, null) != null &&
        (local.log_service_fields[each.key] == null || trimspace(local.log_patterns[each.key]) == "" || can(regex("(?s)^[{].+[}]$", trimspace(local.log_patterns[each.key]))))
      ))
      error_message = "Set a valid log group name and a filter pattern up to 1024 characters, or use a span_filter with an Application Signals environment and exact service and operation values. Span status is ERROR, OK, or UNSET."
    }
  }
}

resource "awscc_cloudwatch_log_alarm" "monitor" {
  for_each                  = { for item in values(local.insights_monitors) : item.monitor_name => item }
  alarm_name                = each.key
  alarm_description         = each.value.rendered_description
  comparison_operator       = local.monitor_alarm_settings[each.key].comparison_operator
  threshold                 = local.monitor_alarm_settings[each.key].threshold
  query_results_to_evaluate = local.monitor_alarm_settings[each.key].evaluation_periods
  query_results_to_alarm    = local.monitor_alarm_settings[each.key].datapoints_to_alarm
  treat_missing_data        = local.monitor_alarm_settings[each.key].treat_missing_data
  actions_enabled           = (length(local.alarm_actions) + length(local.ok_actions)) > 0
  alarm_actions             = local.alarm_actions
  ok_actions                = local.ok_actions
  tags                      = [for key, value in local.monitor_tags[each.key] : { key = key, value = value }]

  scheduled_query_configuration = {
    log_group_identifiers    = local.insights_sources[each.value.monitor_id].log_group_identifiers
    query_string             = local.insights_sources[each.value.monitor_id].query_string
    aggregation_expression   = local.insights_sources[each.value.monitor_id].aggregation
    scheduled_query_role_arn = local.insights_sources[each.value.monitor_id].role_arn
    schedule_configuration = {
      schedule_expression = format("rate(%d %s)", floor(local.monitor_alarm_settings[each.key].period / 60), local.monitor_alarm_settings[each.key].period == 60 ? "minute" : "minutes")
      start_time_offset   = local.monitor_alarm_settings[each.key].period + local.insights_sources[each.value.monitor_id].delay_seconds
      end_time_offset     = local.insights_sources[each.value.monitor_id].delay_seconds
    }
  }

  lifecycle {
    precondition {
      condition     = local.telemetry_source_valid[each.value.monitor_id]
      error_message = "An Insights monitor must select one insights_query source without a preset, metric, metric_query, log_filter, or span_filter."
    }
    precondition {
      condition     = local.telemetry_scope_valid[each.value.monitor_id] && local.telemetry_placeholder_valid[each.value.monitor_id] && local.telemetry_field_valid[each.value.monitor_id] && local.telemetry_local_target[each.value.monitor_id]
      error_message = "Run the alarm in the module's AWS provider account and Region. Inherited queries sharing a log group must set the same service_field and use distinct service names. Use a simple service_field and place {service_name} only in log group identifiers."
    }
    precondition {
      condition = (
        !each.value.dashboard_only &&
        local.monitor_alarm_settings[each.key].period >= 60 &&
        local.monitor_alarm_settings[each.key].period + local.insights_sources[each.value.monitor_id].delay_seconds <= 2592000 &&
        local.insights_sources[each.value.monitor_id].delay_seconds >= 0 &&
        local.insights_sources[each.value.monitor_id].delay_seconds % 1 == 0 &&
        local.monitor_alarm_settings[each.key].period % 60 == 0 &&
        local.monitor_alarm_settings[each.key].datapoints_to_alarm % 1 == 0 &&
        local.monitor_alarm_settings[each.key].evaluation_periods % 1 == 0 &&
        local.monitor_alarm_settings[each.key].datapoints_to_alarm >= 1 &&
        local.monitor_alarm_settings[each.key].datapoints_to_alarm <= local.monitor_alarm_settings[each.key].evaluation_periods &&
        local.monitor_alarm_settings[each.key].evaluation_periods <= 100 &&
        contains(["GreaterThanThreshold", "GreaterThanOrEqualToThreshold", "LessThanThreshold", "LessThanOrEqualToThreshold"], local.monitor_alarm_settings[each.key].comparison_operator)
      )
      error_message = "An Insights monitor requires a period in whole minutes and a non-negative whole-second ingestion delay totaling at most 30 days, 1 through 100 evaluation periods, datapoints to alarm within those periods, a numeric threshold comparison, and dashboard_only disabled."
    }
    precondition {
      condition = (
        length(local.insights_sources[each.value.monitor_id].log_group_identifiers) >= 1 &&
        length(local.insights_sources[each.value.monitor_id].log_group_identifiers) <= 50 &&
        alltrue([
          for group in local.insights_sources[each.value.monitor_id].log_group_identifiers :
          can(regex(local.log_group_name_pattern, group)) || can(regex(local.query_log_group_arn_pattern, group))
        ]) &&
        try(length(trimspace(each.value.monitor.insights_query.query_string)) >= 1, false) &&
        length(local.insights_sources[each.value.monitor_id].query_string) <= 10000 &&
        length(local.insights_sources[each.value.monitor_id].aggregation) <= 2048 &&
        can(regex("^arn:[^:]+:iam::[0-9]{12}:role/.+$", local.insights_sources[each.value.monitor_id].role_arn))
      )
      error_message = "Set 1 to 50 Insights log group names or exact ARNs, a non-empty query up to 10000 characters, an aggregation up to 2048 characters, and the scheduled query IAM role ARN."
    }
  }
}
