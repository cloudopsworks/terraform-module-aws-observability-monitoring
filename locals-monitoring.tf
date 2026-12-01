##
# (c) 2021-2026
#     Cloud Ops Works LLC - https://cloudops.works/
#     Find us on:
#       GitHub: https://github.com/cloudopsworks
#       WebSite: https://cloudops.works
#     Distributed Under Apache v2.0 License
#

locals {
  alarm_targets = coalesce(var.alarm_targets, [])

  configs = yamldecode(file("${path.module}/observability-config.yaml"))
  config_map = {
    for conf in local.configs : conf.name => conf
  }
  monitor_definition_map = local.config_map

  allowed_catalog_placeholders = toset([
    "$${group.service_name}",
    "$${group.cluster_name}",
    "$${group.namespace}",
    "$${group.stage}",
    "$${try(monitor.threshold, 5)}",
    "$${try(monitor.threshold, 10)}",
    "$${try(monitor.threshold, 20)}",
    "$${try(monitor.threshold, 80)}",
    "$${try(monitor.threshold, 100)}",
    "$${try(monitor.threshold, 1000)}",
  ])
  catalog_placeholders         = toset(flatten(regexall("\\$\\{[^}]+\\}", jsonencode(local.configs))))
  unknown_catalog_placeholders = setsubtract(local.catalog_placeholders, local.allowed_catalog_placeholders)

  service_resource_type = {
    eks_service                  = "eks"
    lambda_function              = "lambda"
    elasticbeanstalk_environment = "elasticbeanstalk"
    synthetics_canary            = "synthetics"
    rum_app_monitor              = "rum"
    api_gateway                  = "apigateway"
    ec2_instance                 = "ec2"
    application_load_balancer    = "alb"
    custom                       = "custom"
  }

  monitor_group_rules = {
    for group in var.monitor_groups : group.name => merge(
      { for key, rule in merge(try(group.log_filters, null)) : key => merge(rule, { inherited_source = "log_filter" }) },
      { for key, rule in merge(try(group.span_filters, null)) : key => merge(rule, { inherited_source = "span_filter" }) },
      { for key, rule in merge(try(group.insights_queries, null)) : key => merge(rule, { inherited_source = "insights_query" }) }
    )
  }

  monitor_group_members = flatten([
    for group in var.monitor_groups : [
      for resource in group.monitors : {
        group_name = group.name
        resource   = resource
        overrides = {
          for monitor in try(resource.monitors, []) : monitor.key => monitor
          if try(contains(keys(local.monitor_group_rules[group.name]), monitor.key), false)
        }
      }
      if try(coalesce(resource.enabled, true), true)
    ]
  ])

  monitor_group_resources = [
    for member in local.monitor_group_members : merge(member.resource, {
      monitor_group_name = member.group_name
      monitors = concat(
        [for monitor in try(member.resource.monitors, []) : monitor
          if try(coalesce(monitor.enabled, true), true) && !try(contains(keys(local.monitor_group_rules[member.group_name]), monitor.key), false)
        ],
        [for key, rule in local.monitor_group_rules[member.group_name] : merge(
          rule,
          try(member.overrides[key], {}),
          {
            for source in ["log_filter", "span_filter", "insights_query"] :
            source => merge(try(rule[source], null), try(member.overrides[key][source], null))
            if try(rule[source], null) != null || try(member.overrides[key][source], null) != null
          },
          { key = key, inherited_source = rule.inherited_source }
          )
          if coalesce(try(member.overrides[key].enabled, null), try(rule.enabled, null), true)
        ]
      )
    })
  ]

  v2_monitor_groups = [
    for service_key, service in var.services : {
      service_key = service_key
      service_name = coalesce(
        try(service.resource.eks.service_name, null),
        try(service.resource.lambda.function_name, null),
        try(service.resource.elasticbeanstalk.environment_name, null),
        try(service.resource.synthetics.canary_name, null),
        try(service.resource.rum.app_monitor_name, null),
        try(service.resource.api_gateway.api_name, null),
        try(service.resource.ec2.instance_id, null),
        try(service.resource.load_balancer.arn_suffix, null),
        service_key
      )
      display_name       = coalesce(try(service.display_name, null), service_key)
      monitor_group_name = null
      type               = local.service_resource_type[service.resource_type]
      resource_type      = service.resource_type
      cluster_name       = service.resource_type == "eks_service" ? service.resource.eks.cluster_name : null
      namespace          = service.resource_type == "eks_service" ? service.resource.eks.namespace : null
      function_name      = service.resource_type == "lambda_function" ? service.resource.lambda.function_name : null
      application_name   = service.resource_type == "elasticbeanstalk_environment" ? service.resource.elasticbeanstalk.application_name : null
      environment_name   = service.resource_type == "elasticbeanstalk_environment" ? service.resource.elasticbeanstalk.environment_name : null
      published_metrics  = service.resource_type == "elasticbeanstalk_environment" ? service.resource.elasticbeanstalk.published_metrics : []
      stage              = service.resource_type == "api_gateway" ? service.resource.api_gateway.stage : null
      app_signals        = service.resource.app_signals
      account_id         = try(service.resource.account_id, null)
      region             = try(service.resource.region, null)
      canonical_key = coalesce(
        try(format("eks:%s/%s/%s", service.resource.eks.cluster_name, service.resource.eks.namespace, service.resource.eks.service_name), null),
        try(format("lambda:%s", service.resource.lambda.function_name), null),
        try(format("elasticbeanstalk:%s/%s", service.resource.elasticbeanstalk.application_name, service.resource.elasticbeanstalk.environment_name), null),
        try(format("synthetics:%s", service.resource.synthetics.canary_name), null),
        try(format("rum:%s", service.resource.rum.app_monitor_name), null),
        try(format("apigateway:%s/%s", service.resource.api_gateway.api_name, service.resource.api_gateway.stage), null),
        try(format("ec2:%s", service.resource.ec2.instance_id), null),
        try(format("alb:%s", service.resource.load_balancer.arn_suffix), null),
        format("custom:%s", service_key)
      )
      dashboard = try(service.dashboard, {})
      tags      = try(service.tags, {})
      monitors = [
        for monitor_key, monitor in try(service.monitors, {}) : merge({
          key                   = monitor_key
          target_name           = coalesce(try(monitor.preset, null), monitor_key)
          name                  = coalesce(try(monitor.name, null), upper(replace(monitor_key, "_", " ")))
          priority              = try(monitor.priority, 3)
          dashboard_only        = try(monitor.dashboard_only, null)
          allow_missing_metrics = try(monitor.allow_missing_metrics, false)
          override              = try(monitor.override, false)
          name_override         = try(monitor.name_override, null)
          log_filter            = monitor.log_filter
          span_filter           = monitor.span_filter
          insights_query        = monitor.insights_query
          preset                = monitor.preset
          description_override  = monitor.description_override
          threshold             = try(monitor.threshold, null)
          account_id            = try(service.resource.account_id, null)
          period                = try(monitor.period, null)
          statistic             = try(monitor.statistic, null)
          comparison_operator   = try(monitor.comparison_operator, null)
          evaluation_periods    = try(monitor.evaluation_periods, null)
          datapoints_to_alarm   = try(monitor.datapoints_to_alarm, null)
          treat_missing_data    = try(monitor.treat_missing_data, null)
        }, try(monitor.metric, null) != null ? { metric = monitor.metric } : {}, length(try(monitor.metric_query, [])) > 0 ? { metric_query = monitor.metric_query } : {})
        if try(monitor.enabled, true)
      ]
    }
    if try(service.enabled, true)
  ]

  monitor_groups_input = concat(local.monitor_group_resources, local.v2_monitor_groups)

  service_inventory_from_monitors = {
    for group in local.monitor_groups_input : try(group.canonical_key,
      try(group.type, "") == "eks" ? format("eks:%s/%s/%s", group.cluster_name, group.namespace, group.service_name) :
      try(group.type, "") == "lambda" ? format("lambda:%s", group.service_name) :
      try(group.type, "") == "elasticbeanstalk" ? format("elasticbeanstalk:%s/%s", try(group.application_name, group.service_name), try(group.environment_name, group.service_name)) :
      try(group.type, "") == "synthetics" ? format("synthetics:%s", group.service_name) :
      try(group.type, "") == "rum" ? format("rum:%s", group.service_name) :
      try(group.type, "") == "apigateway" ? format("apigateway:%s/%s", group.service_name, try(group.stage, "default")) :
      try(group.type, "") == "ec2" ? format("ec2:%s", group.service_name) :
      try(group.type, "") == "alb" ? format("alb:%s", group.service_name) :
      format("%s:%s", try(group.type, "custom"), group.service_name)
      ) => {
      key = try(group.canonical_key,
        try(group.type, "") == "eks" ? format("eks:%s/%s/%s", group.cluster_name, group.namespace, group.service_name) :
        try(group.type, "") == "lambda" ? format("lambda:%s", group.service_name) :
        try(group.type, "") == "elasticbeanstalk" ? format("elasticbeanstalk:%s/%s", try(group.application_name, group.service_name), try(group.environment_name, group.service_name)) :
        try(group.type, "") == "synthetics" ? format("synthetics:%s", group.service_name) :
        try(group.type, "") == "rum" ? format("rum:%s", group.service_name) :
        try(group.type, "") == "apigateway" ? format("apigateway:%s/%s", group.service_name, try(group.stage, "default")) :
        try(group.type, "") == "ec2" ? format("ec2:%s", group.service_name) :
        try(group.type, "") == "alb" ? format("alb:%s", group.service_name) :
        format("%s:%s", try(group.type, "custom"), group.service_name)
      )
      display_name  = try(group.display_name, group.service_name)
      resource_type = try(group.resource_type, try(group.type, "custom"))
      service_name  = group.service_name
      group         = group
      dashboard     = try(group.dashboard, {})
      tags          = try(group.tags, {})
      sources       = toset(["monitor_group"])
    }
  }

  normalized_monitor_groups = [
    for group in local.monitor_groups_input : merge(group, {
      monitors = [
        for monitor in try(group.monitors, []) : merge(monitor, {
          telemetry_sources = compact([
            try(monitor.log_filter, null) != null ? "log_filter" : "",
            try(monitor.span_filter, null) != null ? "span_filter" : "",
            try(monitor.insights_query, null) != null ? "insights_query" : ""
          ])
          effective_target = (
            try(monitor.log_filter, null) != null || try(monitor.span_filter, null) != null ||
            try(monitor.insights_query, null) != null || try(monitor.inherited_source, null) != null
          ) ? "custom" : monitor.target_name
          catalog_target = try(coalesce(
            try(monitor.preset, null),
            group.monitor_group_name != null ? try(monitor.target_name, null) : null
          ), null)
          name     = try(coalesce(try(monitor.name, null), upper(replace(monitor.key, "_", " "))), monitor.name)
          priority = try(coalesce(monitor.priority, 3), 3)
        })
      ]
    })
  ]

  groups = flatten([
    for group in local.normalized_monitor_groups : [
      for monitor in group.monitors : {
        monitor_name = coalesce(try(monitor.name_override, null), format("[P%s] [%s] [%s] [%s] %s - %s - %s",
          monitor.priority,
          lower(var.org.organization_unit),
          lower(var.org.environment_name),
          group.service_name,
          monitor.name,
          group.type,
          lower(var.org.environment_type)
        ))
        service_key = try(group.canonical_key,
          try(group.type, "") == "eks" ? format("eks:%s/%s/%s", group.cluster_name, group.namespace, group.service_name) :
          try(group.type, "") == "lambda" ? format("lambda:%s", group.service_name) :
          try(group.type, "") == "elasticbeanstalk" ? format("elasticbeanstalk:%s/%s", try(group.application_name, group.service_name), try(group.environment_name, group.service_name)) :
          try(group.type, "") == "synthetics" ? format("synthetics:%s", group.service_name) :
          try(group.type, "") == "rum" ? format("rum:%s", group.service_name) :
          try(group.type, "") == "apigateway" ? format("apigateway:%s/%s", group.service_name, try(group.stage, "default")) :
          try(group.type, "") == "ec2" ? format("ec2:%s", group.service_name) :
          try(group.type, "") == "alb" ? format("alb:%s", group.service_name) :
          format("%s:%s", try(group.type, "custom"), group.service_name)
        )
        monitor_key        = try(monitor.key, monitor.target_name, monitor.name)
        monitor_group_name = try(group.monitor_group_name, null)
        dashboard_only     = coalesce(try(monitor.dashboard_only, null), try(local.monitor_definition_map[monitor.effective_target].dashboard_only, null), false)
        group              = group
        monitor            = monitor
        config = merge(
          local.monitor_definition_map[monitor.effective_target],
          try({
            namespace   = monitor.metric.namespace
            metric_name = monitor.metric.metric_name
            statistic   = try(monitor.metric.statistic, try(monitor.statistic, null))
            period      = try(monitor.metric.period, try(monitor.period, null))
            unit        = try(monitor.metric.unit, try(monitor.unit, null))
            dimensions  = try(monitor.metric.dimensions, {})
          }, {}),
          {
            for key, value in local.telemetry_defaults : key => value
            if length(monitor.telemetry_sources) > 0 || try(monitor.inherited_source, null) != null
          },
          length(try(monitor.metric_query, [])) > 0 ? {
            metric_query = { for query in monitor.metric_query : query.id => query }
          } : {}
        )
        rendered_description = replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(try(coalesce(try(monitor.description_override, null), try(local.monitor_definition_map[monitor.effective_target].description, null), try(local.monitor_definition_map[monitor.effective_target].description_template, null)), ""), "$${group.service_name}", (try(group.service_name, null) != null ? tostring(group.service_name) : "")), "$${group.cluster_name}", (try(group.cluster_name, null) != null ? tostring(group.cluster_name) : "")), "$${group.namespace}", (try(group.namespace, null) != null ? tostring(group.namespace) : "")), "$${group.stage}", (try(group.stage, null) != null ? tostring(group.stage) : "")), "$${try(monitor.threshold, 5)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "5")), "$${try(monitor.threshold, 10)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "10")), "$${try(monitor.threshold, 20)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "20")), "$${try(monitor.threshold, 80)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "80")), "$${try(monitor.threshold, 100)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "100")), "$${try(monitor.threshold, 1000)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "1000"))
        rendered_dimensions = {
          for dim_key, dim_template in try(merge(local.monitor_definition_map[monitor.effective_target], try(monitor.metric, null) != null ? { dimensions = monitor.metric.dimensions } : {}).dimensions, {}) :
          dim_key => replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(tostring(dim_template), "$${group.service_name}", (try(group.service_name, null) != null ? tostring(group.service_name) : "")), "$${group.cluster_name}", (try(group.cluster_name, null) != null ? tostring(group.cluster_name) : "")), "$${group.namespace}", (try(group.namespace, null) != null ? tostring(group.namespace) : "")), "$${group.stage}", (try(group.stage, null) != null ? tostring(group.stage) : "")), "$${try(monitor.threshold, 5)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "5")), "$${try(monitor.threshold, 10)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "10")), "$${try(monitor.threshold, 20)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "20")), "$${try(monitor.threshold, 80)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "80")), "$${try(monitor.threshold, 100)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "100")), "$${try(monitor.threshold, 1000)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "1000"))
        }
        rendered_metric_query = {
          for query_key, query in try(merge(local.monitor_definition_map[monitor.effective_target], length(try(monitor.metric_query, [])) > 0 ? { metric_query = { for query in monitor.metric_query : query.id => query } } : {}).metric_query, {}) :
          query_key => merge(query, try(query.metric, null) != null ? {
            metric = merge(query.metric, {
              dimensions = {
                for dim_key, dim_template in merge(try(query.dimensions, {}), try(query.metric.dimensions, {})) :
                dim_key => replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(tostring(dim_template), "$${group.service_name}", (try(group.service_name, null) != null ? tostring(group.service_name) : "")), "$${group.cluster_name}", (try(group.cluster_name, null) != null ? tostring(group.cluster_name) : "")), "$${group.namespace}", (try(group.namespace, null) != null ? tostring(group.namespace) : "")), "$${group.stage}", (try(group.stage, null) != null ? tostring(group.stage) : "")), "$${try(monitor.threshold, 5)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "5")), "$${try(monitor.threshold, 10)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "10")), "$${try(monitor.threshold, 20)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "20")), "$${try(monitor.threshold, 80)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "80")), "$${try(monitor.threshold, 100)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "100")), "$${try(monitor.threshold, 1000)}", (try(monitor.threshold, null) != null ? tostring(monitor.threshold) : "1000"))
              }
            })
          } : {})
        }
      }
    ]
  ])

  monitor_instances = [
    for item in local.groups : merge(item, {
      monitor_id = jsonencode([item.service_key, item.monitor_group_name, item.monitor_key])
      monitor_name = (
        (length(item.monitor.telemetry_sources) > 0 || try(item.monitor.inherited_source, null) != null) &&
        try(coalesce(item.monitor.name_override, null), null) == null
        ) ? format(
        "%s [%s]",
        substr(item.monitor_name, 0, 244),
        substr(sha1(jsonencode([item.service_key, item.monitor_group_name, item.monitor_key])), 0, 8)
      ) : item.monitor_name
    })
  ]

  alarm_rules = {
    for group in local.monitor_instances : group.monitor_name => group
    if !group.dashboard_only || contains(group.monitor.telemetry_sources, "insights_query") || try(group.monitor.inherited_source, null) == "insights_query"
  }

  groups_map = {
    for name, group in local.alarm_rules : name => group
    if !contains(group.monitor.telemetry_sources, "insights_query") && try(group.monitor.inherited_source, null) != "insights_query"
  }

  dashboard_monitor_map = {
    for group in local.monitor_instances : group.monitor_id => group
  }

  sns_actions    = [for item in data.aws_sns_topic.sns : item.arn]
  lambda_actions = [for item in data.aws_lambda_function.lambda : item.arn]
  alarm_actions  = concat(local.sns_actions, local.lambda_actions)
  ok_actions     = concat(local.sns_actions, local.lambda_actions)
}
