##
# (c) 2021-2026
#     Cloud Ops Works LLC - https://cloudops.works/
#     Find us on:
#       GitHub: https://github.com/cloudopsworks
#       WebSite: https://cloudops.works
#     Distributed Under Apache v2.0 License
#

## Settings for the monitoring module - yaml format
# slo_settings:
#   service_level_objectives:
#     - name: "Golden Signal SLO"
#       description: "Service Level Objective 1"   # (Optional) Description for the SLO. Default: generated from the SLO name.
#       type: golden-signal                        # (Required) SLO type. Valid values: golden-signal, golden-signal-op, operational, metric-query, request-based, synthetics, rum.
#       service_level_indicator:
#         eks:                                     # (Optional) EKS service identity.
#           cluster_name: "my-cluster"             # (Required) EKS cluster name.
#           namespace: "my-namespace"              # (Required) Kubernetes namespace.
#           name: "my-service"                     # (Required) Kubernetes service name.
#         lambda:                                  # (Optional) Lambda service identity.
#           function_name: "my-function"           # (Required) Lambda function name.
#         synthetics:                              # (Optional) CloudWatch Synthetics canary identity, used by type synthetics.
#           canary_name: "my-canary"               # (Required) Canary name used by the CanaryName CloudWatch dimension.
#         rum:                                     # (Optional) CloudWatch RUM app monitor identity, used by type rum.
#           app_monitor_name: "my-web-app"         # (Required) App monitor name used by the application_name CloudWatch dimension.
#         api_gateway:                             # (Optional) API Gateway REST API stage identity for metric-query/request-based SLOs.
#           api_name: "orders-api"                 # (Required) REST API name used by the ApiName CloudWatch dimension.
#           stage: "prod"                          # (Required) Stage used by the Stage CloudWatch dimension.
#         ec2:                                     # (Optional) EC2 instance identity for metric-query SLOs.
#           instance_id: "i-0123456789abcdef0"     # (Required) Instance ID used by the InstanceId CloudWatch dimension.
#         load_balancer:                           # (Optional) Application Load Balancer identity for metric-query/request-based SLOs.
#           arn_suffix: "app/public/50dc6c495c0c"  # (Required) Final ARN portion used by the LoadBalancer CloudWatch dimension.
#         metric_type: AVAILABILITY                # (Optional for synthetics/rum) synthetics: AVAILABILITY (SuccessPercent), LATENCY (Duration); default AVAILABILITY. rum: LATENCY, LCP, CLS, FID, INP, JS_ERRORS, HTTP_ERRORS, APDEX; default LATENCY.
#         threshold: 100                           # (Optional for synthetics/rum) SLI threshold. Defaults: synthetics AVAILABILITY 100; rum LATENCY 3000, LCP 2500, CLS 0.1, FID 100, INP 200. Required for synthetics LATENCY, JS_ERRORS, HTTP_ERRORS; ignored for APDEX.
#         comparison: LessThan                     # (Optional) Comparison operator. Default: LessThan.
#         latency_threshold: 100                   # (Required for golden-signal/golden-signal-op) Latency threshold in milliseconds.
#         availability_threshold: 99.9             # (Required for golden-signal-op) Application Signals availability threshold in percent, evaluated across all operations.
#         latency_statistic: p99                   # (Optional for golden-signal-op) Statistic for the LATENCY SLO. Valid values: Average, p50, p90, p95, p99, etc. Default: p99.
#         errors_threshold: 5                      # (Required for golden-signal) Error threshold.
#         saturation_threshold: 80                 # (Required for golden-signal) Saturation threshold.
#         saturation_metric: CPU                   # (Optional) Saturation metric. Valid values: CPU, MEMORY. Default: CPU.
#         traffic_threshold: 1000                  # (Required for golden-signal) Traffic threshold.
#         period_seconds: 300                      # (Optional) Period in seconds. Default: 300.
#         alarm:                                    # (Optional) Burn-rate alarm settings. Default: disabled.
#           enabled: false                          # (Optional) Whether to create a burn-rate alarm. Default: false.
#           priority: 1                             # (Optional) Alarm priority used in the generated name. Default: 1.
#           threshold: 1                            # (Optional) Burn-rate threshold. Default: 1.
#           datapoints_to_alarm: 1                  # (Optional) Consecutive breaching datapoints required. Default: 1.
#           period: 60                              # (Optional) CloudWatch alarm evaluation period in seconds. Default: 60.
#           look_back_window_minutes: 60            # (Optional) Burn-rate look-back window in minutes. Default: 60.
#       goal:
#         attainment: 99.9                         # (Optional) Attainment percentage. Default: 99.9.
#         duration: 7                              # (Optional) Rolling interval duration. Default: 7.
#         duration_unit: DAY                       # (Optional) Valid values: DAY, HOUR, WEEK, MONTH, YEAR. Default: DAY.
#       tags: {}                                   # (Optional) Additional SLO tags. Default: {}.
variable "slo_settings" {
  description = "Legacy SLO settings for the monitoring module. Kept for backward compatibility."
  type        = any
  default     = {}
  nullable    = false
}

## Monitoring groups configuration - yaml format
# monitor_groups:
#   - name: applications                              # (Required) Unique monitor group and fleet dashboard name.
#     log_filters: # (Optional) Log rules applied to every resource in this group. Default: {}.
#       application_errors: # (Required) Stable rule key used for member overrides.
#         threshold: 5 # (Optional) Alarm at 5 matches or more. Filter default: 1.
#         period: 300 # (Optional) Count matches per 300 seconds. Filter default: 60.
#         log_filter: # (Required for log_filters) Log pattern source.
#           log_group_name: /apps/prod/{service_name} # (Required) Existing log group. {service_name} expands to the resource name.
#           pattern: '{ $.level = "ERROR" }' # (Required) CloudWatch Logs filter pattern.
#           service_field: service # (Optional) Top-level JSON field containing the service name for shared groups.
#     span_filters: # (Optional) Span rules applied to every resource in this group. Default: {}.
#       failed_requests: # (Required) Stable rule key used for member overrides.
#         span_filter: # (Required for span_filters) Application Signals span source.
#           status: ERROR # (Optional) Span status. Valid values: ERROR, OK, UNSET.
#     insights_queries: # (Optional) Logs Insights rules applied to every resource in this group. Default: {}.
#       declined_payments: # (Required) Stable rule key used for member overrides.
#         insights_query: # (Required for insights_queries) Scheduled Logs Insights query.
#           log_group_identifiers: # (Required) Existing log group names or ARNs.
#             - /apps/prod/{service_name}
#           query_string: 'filter event = "payment_declined"' # (Required) Logs Insights QL query.
#           service_field: service                  # (Optional) Top-level field containing the service name for shared groups.
#           scheduled_query_role_arn: arn:aws:iam::123456789012:role/observability-log-queries # (Required) Existing scheduled query role.
#           aggregation_expression: count(*) # (Optional) Result aggregation. Default: count(*).
#           ingestion_delay_seconds: 60 # (Optional) Offset the query window for late records. Default: 0.
#     monitors:
#       - service_name: "checkout-helm"              # (Required) Service or resource name used by monitor presets.
#         type: eks                                  # (Required) Resource type. Valid values: eks, lambda, apigateway, ec2, alb, elasticbeanstalk, custom.
#         cluster_name: "eks-main"                  # (Required for eks) EKS cluster name.
#         namespace: "default"                      # (Required for eks) Kubernetes namespace.
#         app_signals: # (Optional) Application Signals identity for span rules.
#           service: checkout-helm # (Optional) Override the resource service name for span matching.
#           environment: eks:eks-prod-use1/checkout-prod # (Optional for EKS and Lambda) Application Signals environment for span matching.
#         monitors:
#           - key: application_errors               # (Required for group overrides) Match the group rule key.
#             threshold: 10                         # (Optional) Override just this member's threshold.
#           - key: failed_requests                  # (Required for group overrides) Match the group rule key.
#             enabled: false                         # (Optional) Disable just this member's inherited rule.
#           - name: "REQUEST LATENCY"               # (Required) Alarm display name.
#             target_name: lat_eks_service_requests_apm # (Required) Built-in preset key, or custom for an inline metric.
#             priority: 2                           # (Required) Alarm priority used in the generated name.
#             threshold: 80                         # (Optional) Alarm threshold; preset default applies when omitted.
variable "monitor_groups" {
  description = "Named monitor groups containing resource monitor definitions; each group is the boundary for an optional fleet dashboard."
  type        = any
  default     = []
  nullable    = false

  validation {
    condition = try(alltrue([
      for monitor_group in var.monitor_groups :
      length(trimspace(monitor_group.name)) > 0 && length(monitor_group.monitors) >= 0
    ]), false)
    error_message = "Each monitor_groups entry must have a non-empty name and a monitors list."
  }

  validation {
    condition     = try(length(distinct([for monitor_group in var.monitor_groups : monitor_group.name])) == length(var.monitor_groups), false)
    error_message = "Each monitor_groups name must be unique."
  }
  validation {
    condition = try(alltrue([
      for group in var.monitor_groups :
      length(keys(try(merge(group.log_filters), {}))) +
      length(keys(try(merge(group.span_filters), {}))) +
      length(keys(try(merge(group.insights_queries), {}))) == length(distinct(concat(
        keys(try(merge(group.log_filters), {})),
        keys(try(merge(group.span_filters), {})),
        keys(try(merge(group.insights_queries), {}))
      )))
    ]), false)
    error_message = "Group-wide log_filters, span_filters, and insights_queries must use distinct monitor keys within a group."
  }

  validation {
    condition = try(alltrue(flatten([
      for group in var.monitor_groups : [
        for source, rules in {
          log_filter     = try(group.log_filters, null)
          span_filter    = try(group.span_filters, null)
          insights_query = try(group.insights_queries, null)
          } : [
          for rule in merge(rules) :
          !try(coalesce(rule.enabled, true), true) || (
            try(rule[source], null) != null && can(merge(rule[source])) &&
            try(length(rule.metric_query), 0) == 0 &&
            alltrue([for other in ["log_filter", "span_filter", "insights_query", "metric", "target_name", "preset"] :
              other == source || try(rule[other], null) == null
            ])
          )
        ]
      ]
    ])), false)
    error_message = "Each group-wide rule must declare the source matching its group map (log_filter, span_filter, or insights_query). Use that source alone."
  }

}

variable "alarm_targets" {
  description = "List of alarm action targets. Supported types are `sns` and `lambda`; empty or null disables actions."
  type = list(object({
    type = string
    name = string
  }))
  default  = []
  nullable = true
}

## Typed service observability configuration - yaml format
# services:
#   orders-api:
#     resource_type: api_gateway                    # (Required) Valid values: eks_service, lambda_function, elasticbeanstalk_environment, synthetics_canary, rum_app_monitor, api_gateway, ec2_instance, application_load_balancer, custom.
#     resource:
#       api_gateway:                                # (Required for api_gateway) API Gateway REST API stage identity.
#         api_name: orders-api                      # (Required) REST API name used by the ApiName CloudWatch dimension.
#         stage: prod                               # (Required) API stage used by the Stage CloudWatch dimension.
#       synthetics:                                 # (Required for synthetics_canary) CloudWatch Synthetics canary identity.
#         canary_name: checkout-canary              # (Required) Canary name used by the CanaryName CloudWatch dimension.
#       rum:                                        # (Required for rum_app_monitor) CloudWatch RUM app monitor identity.
#         app_monitor_name: checkout-web            # (Required) App monitor name used by the application_name CloudWatch dimension.
#       ec2:                                        # (Required for ec2_instance) EC2 instance identity.
#         instance_id: i-0123456789abcdef0          # (Required) EC2 instance ID used by the InstanceId CloudWatch dimension.
#       load_balancer:                              # (Required for application_load_balancer) Application Load Balancer identity.
#         arn_suffix: app/orders/50dc6c495c0c9188   # (Required) Final ARN portion used by the LoadBalancer CloudWatch dimension.
#     monitors:
#       latency:
#         preset: lat_apigateway_service_requests   # (Optional) Built-in/custom monitor preset. Default: monitor key.
#         priority: 2                               # (Optional) Alarm priority. Default: 3.
#         threshold: 500                            # (Optional) Alarm threshold. Default: preset-specific.
#       application_errors:
#         log_filter:                              # (Optional) Count matching events in one existing log group.
#           log_group_name: /apps/prod/checkout     # (Required) Existing CloudWatch Logs group.
#           pattern: '{ $.level = "ERROR" }'        # (Required) CloudWatch Logs filter pattern.
#           service_field: service                  # (Optional) Top-level JSON field containing the service name for shared groups.
#         threshold: 5                              # (Optional) Default: 1.
#         period: 300                               # (Optional) Default: 60 seconds.
#       failed_spans:
#         span_filter:                             # (Optional) Count ingested Application Signals spans from this service and environment.
#           operation: "POST /orders/{id}"          # (Optional) Exact operation.
#           status: ERROR                           # (Optional) Valid values: ERROR, OK, UNSET.
#       declined_payments:
#         insights_query:                          # (Optional) Native CloudWatch Logs Insights alarm.
#           log_group_identifiers:                  # (Required) Existing log group names or ARNs.
#             - /apps/prod/checkout
#           query_string: 'filter event = "payment_declined"' # (Required) Logs Insights QL query.
#           service_field: service                  # (Optional) Top-level field containing the service name for shared groups.
#           scheduled_query_role_arn: arn:aws:iam::123456789012:role/observability-log-queries # (Required) Existing scheduled query role.
#           aggregation_expression: count(*)        # (Optional) Default: count(*).
#           ingestion_delay_seconds: 60 # (Optional) Offset the query window for late records. Default: 0.
#     slos:
#       latency:
#         type: metric-query                        # (Required) Valid values: golden-signal, golden-signal-op, operational, metric-query, request-based, synthetics, rum.
#         preset: lat_apigateway_service_requests   # (Required for metric-query/request-based) metric-query: any monitor preset. request-based: eb_5xx_availability, apigateway_5xx_availability, apigateway_4xx_availability, alb_target_5xx_availability, alb_elb_5xx_availability.
#         comparison: LessThan                      # (Optional) SLI comparison operator. Default: LessThan.
#         threshold: 500                            # (Required for metric-query) SLI threshold.
#       availability:
#         type: synthetics                          # (Required) Synthetics canary SLO; requires resource.synthetics.
#         metric_type: AVAILABILITY                 # (Optional) Valid values: AVAILABILITY (SuccessPercent), LATENCY (Duration). Default: AVAILABILITY.
#         comparison: GreaterThanOrEqualTo          # (Optional) SLI comparison operator. Default: GreaterThanOrEqualTo for AVAILABILITY, LessThan for LATENCY.
#         threshold: 100                            # (Optional) SLI threshold. Default: 100 for AVAILABILITY; required for LATENCY (milliseconds).
#         statistic: Average                        # (Optional) SLI statistic. Default: Average.
#         period_seconds: 300                       # (Optional) SLI period in seconds. Default: 300.
#       golden_op:
#         type: golden-signal-op                    # (Required) Application Signals LATENCY + AVAILABILITY SLO pair across all operations.
#         latency_threshold: 300                    # (Required) Latency threshold in milliseconds.
#         latency_statistic: p99                    # (Optional) Statistic for the LATENCY SLO. Valid values: Average, p50, p90, p95, p99, etc. Default: p99.
#         availability_threshold: 99.9              # (Required) Availability threshold in percent.
#       web_vitals:
#         type: rum                                 # (Required) RUM app monitor SLO; requires resource.rum.
#         metric_type: LCP                          # (Optional) Valid values: LATENCY, LCP, CLS, FID, INP, JS_ERRORS, HTTP_ERRORS, APDEX. Default: LATENCY.
#         comparison: LessThan                      # (Optional) SLI comparison operator. Default: LessThan.
#         threshold: 2500                           # (Optional) SLI threshold. Defaults: LATENCY 3000 ms, LCP 2500 ms, CLS 0.1, FID 100 ms, INP 200 ms; required for JS_ERRORS/HTTP_ERRORS; ignored for APDEX.
#         statistic: p75                            # (Optional) SLI statistic. Default: Average for LATENCY, p75 for web vitals, Sum for error counts.
#         alarm:                                     # (Optional) Application Signals burn-rate alarm settings. Default: disabled.
#           enabled: false                           # (Optional) Whether to create the burn-rate alarm. Default: false.
#           priority: 1                              # (Optional) Alarm priority used in the generated name. Default: 1.
#           threshold: 1                             # (Optional) Burn-rate threshold; values above 1 consume budget faster than the SLO baseline. Default: 1.
#           datapoints_to_alarm: 1                   # (Optional) Consecutive breaching datapoints required. Default: 1.
#           period: 60                               # (Optional) CloudWatch alarm evaluation period in seconds. Default: 60.
#           look_back_window_minutes: 60             # (Optional) Burn-rate calculation window in minutes. Default: 60.
variable "services" {
  description = "Typed v2 service observability definitions for alarms, SLOs, and dashboards."
  type = map(object({
    enabled       = optional(bool, true)
    display_name  = optional(string)
    resource_type = string
    profile       = optional(string)

    resource = object({
      account_id = optional(string)
      region     = optional(string)
      partition  = optional(string, "aws")

      eks = optional(object({
        cluster_name = string
        namespace    = string
        service_name = string
      }))

      lambda = optional(object({
        function_name = string
        alias         = optional(string)
      }))

      elasticbeanstalk = optional(object({
        application_name         = string
        environment_name         = string
        platform                 = optional(string, "linux")
        enhanced_health_required = optional(bool, true)
        published_metrics        = optional(set(string), ["EnvironmentHealth"])
      }))

      synthetics = optional(object({
        canary_name = string
      }))

      rum = optional(object({
        app_monitor_name = string
      }))

      api_gateway = optional(object({
        api_name = string
        stage    = string
      }))

      ec2 = optional(object({
        instance_id = string
      }))

      load_balancer = optional(object({
        arn_suffix = string
      }))

      app_signals = optional(object({
        enabled     = optional(bool, true)
        environment = optional(string)
        service     = optional(string)
      }), {})

      dimensions = optional(map(string), {})
    })

    monitors = optional(map(object({
      enabled               = optional(bool, true)
      preset                = optional(string)
      name                  = optional(string)
      priority              = optional(number, 3)
      threshold             = optional(number)
      comparison_operator   = optional(string)
      evaluation_periods    = optional(number)
      datapoints_to_alarm   = optional(number)
      period                = optional(number)
      statistic             = optional(string)
      unit                  = optional(string)
      treat_missing_data    = optional(string)
      dashboard_only        = optional(bool)
      allow_missing_metrics = optional(bool, false)
      override              = optional(bool, false)
      name_override         = optional(string)
      description_override  = optional(string)
      log_filter = optional(object({
        log_group_name = string
        pattern        = string
        service_field  = optional(string)
      }))
      span_filter = optional(object({
        operation = optional(string)
        status    = optional(string)
      }))
      insights_query = optional(object({
        log_group_identifiers    = list(string)
        query_string             = string
        service_field            = optional(string)
        scheduled_query_role_arn = string
        aggregation_expression   = optional(string)
        ingestion_delay_seconds  = optional(number)
      }))
      metric = optional(object({
        namespace   = string
        metric_name = string
        dimensions  = optional(map(string), {})
        statistic   = optional(string)
        period      = optional(number)
        unit        = optional(string)
      }))
      metric_query = optional(list(object({
        id          = string
        expression  = optional(string)
        label       = optional(string)
        return_data = optional(bool, true)
        metric = optional(object({
          namespace   = string
          metric_name = string
          dimensions  = optional(map(string), {})
          statistic   = string
          period      = optional(number)
          unit        = optional(string)
        }))
      })), [])
      dashboard = optional(object({
        widget_type = optional(string, "metric")
        title       = optional(string)
        width       = optional(number, 12)
        height      = optional(number, 6)
      }), {})
    })), {})

    slos = optional(map(object({
      enabled                = optional(bool, true)
      type                   = string
      preset                 = optional(string)
      name_override          = optional(string)
      description            = optional(string)
      comparison             = optional(string)
      comparisson            = optional(string)
      threshold              = optional(number)
      metric_type            = optional(string)
      statistic              = optional(string)
      period_seconds         = optional(number)
      operations             = optional(list(string), [])
      latency_threshold      = optional(number)
      availability_threshold = optional(number)
      latency_statistic      = optional(string)
      errors_threshold       = optional(number)
      traffic_threshold      = optional(number)
      saturation_threshold   = optional(number)
      saturation_metric      = optional(string)
      alarm = optional(object({
        enabled                  = optional(bool, false)
        priority                 = optional(number, 1)
        threshold                = optional(number, 1)
        datapoints_to_alarm      = optional(number, 1)
        period                   = optional(number, 60)
        look_back_window_minutes = optional(number, 60)
      }), {})
      goal = optional(object({
        attainment        = optional(number, 99.9)
        duration          = optional(number, 7)
        duration_unit     = optional(string, "DAY")
        warning_threshold = optional(number, 80)
      }), {})
    })), {})

    dashboard = optional(object({
      enabled     = optional(bool, true)
      presets     = optional(list(string), [])
      runbook_url = optional(string)
      custom_widgets = optional(list(object({
        id         = string
        position   = optional(string, "append")
        type       = string
        title      = optional(string)
        markdown   = optional(string)
        width      = optional(number)
        height     = optional(number)
        properties = optional(any)
      })), [])
    }), {})

    tags = optional(map(string), {})
  }))
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for service_key, service in var.services :
      compact([
        try(service.resource.eks, null) != null ? "eks_service" : "",
        try(service.resource.lambda, null) != null ? "lambda_function" : "",
        try(service.resource.elasticbeanstalk, null) != null ? "elasticbeanstalk_environment" : "",
        try(service.resource.synthetics, null) != null ? "synthetics_canary" : "",
        try(service.resource.rum, null) != null ? "rum_app_monitor" : "",
        try(service.resource.api_gateway, null) != null ? "api_gateway" : "",
        try(service.resource.ec2, null) != null ? "ec2_instance" : "",
        try(service.resource.load_balancer, null) != null ? "application_load_balancer" : "",
        length(try(service.resource.dimensions, {})) > 0 ? "custom" : "",
      ]) == tolist([service.resource_type])
    ])
    error_message = "Each service must match exactly one identity block for its resource_type; custom services require non-empty dimensions."
  }

  validation {
    condition = alltrue(flatten([
      for service_key, service in var.services : [
        for slo_key, slo in try(service.slos, {}) :
        try(slo.comparison, null) == null || try(slo.comparisson, null) == null || try(slo.comparison, null) == try(slo.comparisson, null)
      ]
    ]))
    error_message = "A service SLO cannot set both comparison and comparisson with different values. Use comparison; comparisson is a deprecated compatibility alias."
  }
}

variable "resource_profiles" {
  description = "Custom resource profiles keyed by profile name."
  type = map(object({
    resource_type = string
    identity = object({
      required_fields      = list(string)
      canonical_key_format = string
      environment_format   = optional(string)
      service_name_from    = string
    })
    capabilities = object({
      latency           = optional(bool, false)
      errors            = optional(bool, false)
      faults            = optional(bool, false)
      traffic           = optional(bool, false)
      saturation        = optional(bool, false)
      health            = optional(bool, false)
      app_signals_slo   = optional(bool, false)
      metric_query_slo  = optional(bool, false)
      request_based_slo = optional(bool, false)
    })
    default_monitor_presets   = optional(map(string), {})
    default_dashboard_presets = optional(list(string), [])
    prerequisites             = optional(list(string), [])
  }))
  default  = {}
  nullable = false
}

## CloudWatch dashboard generation settings - yaml format
# dashboards:
#   enabled: false              # (Optional) Create dashboards. Default: false.
#   name_prefix: observability  # (Optional) Dashboard name prefix. Default: module system short name.
#   create_fleet: true          # (Optional) Create one fleet dashboard per monitor group. Default: true.
#   create_per_service: true    # (Optional) Create one dashboard per monitored service. Default: true.
#   include_slo_only: true      # (Optional) Include SLO-only services in per-service dashboards. Default: true.
variable "dashboard_settings" {
  description = "Opt-in CloudWatch dashboard generation settings; fleet dashboards are scoped to named monitor groups."
  type = object({
    enabled            = optional(bool, false)
    name_prefix        = optional(string)
    create_fleet       = optional(bool, true)
    create_per_service = optional(bool, true)
    include_slo_only   = optional(bool, true)
    period             = optional(number, 300)
    start              = optional(string, "-PT6H")
    widgets_per_row    = optional(number, 2)
    presets            = optional(list(string), ["golden-signals", "alarm-status", "slo-health"])
    custom_widgets = optional(list(object({
      id         = string
      position   = optional(string, "append")
      type       = string
      title      = optional(string)
      markdown   = optional(string)
      width      = optional(number)
      height     = optional(number)
      properties = optional(any)
    })), [])
  })
  default  = {}
  nullable = false
}
