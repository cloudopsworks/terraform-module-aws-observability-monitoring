mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_data "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:123456789012:monitor-alarms"
    }
  }

  mock_resource "aws_cloudwatch_metric_alarm" {
    defaults = {
      arn = "arn:aws:cloudwatch:us-east-1:123456789012:alarm:mock-metric-alarm"
    }
  }
}

mock_provider "awscc" {
  mock_resource "awscc_cloudwatch_log_alarm" {
    defaults = {
      arn = "arn:aws:cloudwatch:us-east-1:123456789012:alarm:mock-query-alarm"
    }
  }
}

variables {
  org = {
    organization_name = "Cloud Ops Works"
    organization_unit = "Platform"
    environment_type  = "production"
    environment_name  = "prod"
  }
}

run "service_filters_and_native_insights" {
  command = plan

  variables {
    services = yamldecode(file("tests/fixtures/service-monitor-filters.yaml")).services
    alarm_targets = [{
      type = "sns"
      name = "monitor-alarms"
    }]
    dashboard_settings = {
      enabled = true
    }
  }

  assert {
    condition = toset(keys(output.alarm_names["eks:eks-apps/prod/checkout"])) == toset([
      "latency", "payment_declined", "charge_failures", "slow_checkout"
    ])
    error_message = "Only the enabled alarm rules should appear beside the existing latency alarm."
  }

  assert {
    condition     = keys(output.alarm_names) == ["eks:eks-apps/prod/checkout"]
    error_message = "The disabled service should not create any alarm."
  }

  assert {
    condition     = length(aws_cloudwatch_log_metric_filter.monitor) == 4 && length(aws_cloudwatch_metric_alarm.monitor) == 3
    error_message = "A dashboard-only filter still publishes its metric. Disabled filters and native queries must not create metric alarms."
  }

  assert {
    condition = one([
      for key, filter in aws_cloudwatch_log_metric_filter.monitor : (
        filter.log_group_name == "/apps/prod/checkout-v2" &&
        filter.pattern == "{ $.event = \"payment_declined\" }" &&
        one(filter.metric_transformation).value == "1" &&
        one(filter.metric_transformation).default_value == "0" &&
        output.alarm_names["eks:eks-apps/prod/checkout"].payment_declined == "Checkout payment declines" &&
        one([
          for alarm in [aws_cloudwatch_metric_alarm.monitor["Checkout payment declines"]] :
          alarm.namespace == one(filter.metric_transformation).namespace &&
          alarm.metric_name == one(filter.metric_transformation).name &&
          alarm.statistic == "Sum" && alarm.threshold == 5 && alarm.period == 300
        ])
      )
      if key == jsonencode(["eks:eks-apps/prod/checkout", null, "payment_declined"])
    ])
    error_message = "The payment alarm must sum the exact metric produced by its filter."
  }

  assert {
    condition = (
      output.alarm_names["eks:eks-apps/prod/checkout"].latency == "Checkout latency" &&
      length(aws_cloudwatch_metric_alarm.monitor["Checkout latency"].metric_query) > 0 &&
      aws_cloudwatch_metric_alarm.monitor["Checkout latency"].metric_name == null &&
      toset([
        for key, filter in aws_cloudwatch_log_metric_filter.monitor : filter.log_group_name
        if jsondecode(key)[2] == "retry_volume"
      ]) == toset(["/apps/prod/checkout", "/apps/prod/payments"])
    )
    error_message = "Filters sharing an alarm name must keep their own metrics without rerouting the APM alarm."
  }

  assert {
    condition = length([
      for filter in values(aws_cloudwatch_log_metric_filter.monitor) : filter
      if filter.log_group_name == "aws/spans" &&
      strcontains(filter.pattern, "aws.local.service") && strcontains(filter.pattern, "\"checkout-api\"") &&
      strcontains(filter.pattern, "aws.local.environment") && strcontains(filter.pattern, "\"checkout-production\"") &&
      strcontains(filter.pattern, "aws.local.operation") && strcontains(filter.pattern, "\"POST /charge/{id}\"") &&
      strcontains(filter.pattern, "\"ERROR\"")
    ]) == 1
    error_message = "Span matching must include the explicit APM service, environment, operation and status."
  }

  assert {
    condition = one([
      for alarm in values(awscc_cloudwatch_log_alarm.monitor) : (
        alarm.comparison_operator == "GreaterThanThreshold" &&
        alarm.threshold == 750 &&
        alarm.query_results_to_evaluate == 3 &&
        alarm.query_results_to_alarm == 2 &&
        alarm.treat_missing_data == "breaching" &&
        alarm.actions_enabled &&
        contains(alarm.alarm_actions, "arn:aws:sns:us-east-1:123456789012:monitor-alarms") &&
        contains(alarm.ok_actions, "arn:aws:sns:us-east-1:123456789012:monitor-alarms") &&
        alarm.scheduled_query_configuration.log_group_identifiers[0] == "/apps/prod/checkout" &&
        alarm.scheduled_query_configuration.query_string == "fields duration | filter event = \"checkout\"" &&
        alarm.scheduled_query_configuration.aggregation_expression == "avg(duration)" &&
        alarm.scheduled_query_configuration.scheduled_query_role_arn == "arn:aws:iam::123456789012:role/CloudWatchLogAlarmQuery" &&
        alarm.scheduled_query_configuration.schedule_configuration.schedule_expression == "rate(5 minutes)" &&
        alarm.scheduled_query_configuration.schedule_configuration.start_time_offset == 360 &&
        alarm.scheduled_query_configuration.schedule_configuration.end_time_offset == 60
      )
    ])
    error_message = "The native query alarm must use the configured source, timing, aggregate and common alarm fields."
  }

  assert {
    condition = (
      output.alarm_arns["eks:eks-apps/prod/checkout"].slow_checkout == "arn:aws:cloudwatch:us-east-1:123456789012:alarm:mock-query-alarm" &&
      anytrue([
        for widget in jsondecode(aws_cloudwatch_dashboard.service["eks:eks-apps/prod/checkout"].dashboard_body).widgets :
        try(widget.type == "alarm" && contains(widget.properties.alarms, output.alarm_arns["eks:eks-apps/prod/checkout"].slow_checkout), false)
      ]) &&
      length([
        for widget in jsondecode(aws_cloudwatch_dashboard.service["eks:eks-apps/prod/checkout"].dashboard_body).widgets :
        widget if widget.type == "metric"
      ]) == 4 &&
      length([
        for widget in jsondecode(aws_cloudwatch_dashboard.service["lambda:payments"].dashboard_body).widgets :
        widget if widget.type == "metric"
      ]) == 1
    )
    error_message = "The checkout dashboard must list the query alarm, and both services must show their metric-only retry rules."
  }
}

run "group_filters_inherit_and_override_per_member" {
  command = plan

  variables {
    monitor_groups = yamldecode(file("tests/fixtures/service-monitor-filters.yaml")).monitor_groups
    dashboard_settings = {
      enabled = true
    }
  }

  assert {
    condition = (
      toset(keys(output.alarm_names["eks:eks-apps/prod/inventory"])) == toset(["application_errors", "stock_updates", "error_events"]) &&
      toset(keys(output.alarm_names["eks:eks-apps/prod/payments"])) == toset(["application_errors", "failed_requests", "error_events"]) &&
      length(aws_cloudwatch_log_metric_filter.monitor) == 4
    )
    error_message = "A member must be able to disable an inherited rule and add a local rule independently."
  }

  assert {
    condition = {
      for key, filter in aws_cloudwatch_log_metric_filter.monitor : jsondecode(key)[0] => {
        log_group = filter.log_group_name
        pattern   = filter.pattern
        threshold = aws_cloudwatch_metric_alarm.monitor[output.alarm_names[jsondecode(key)[0]].application_errors].threshold
        period    = aws_cloudwatch_metric_alarm.monitor[output.alarm_names[jsondecode(key)[0]].application_errors].period
      }
      if jsondecode(key)[2] == "application_errors"
      } == {
      "eks:eks-apps/prod/inventory" = {
        log_group = "/apps/prod/backend"
        pattern   = "{ ($.service = \"inventory\") && ($.level = \"FATAL\") }"
        threshold = 10
        period    = 300
      }
      "eks:eks-apps/prod/payments" = {
        log_group = "/apps/prod/backend"
        pattern   = "{ ($.service = \"payments\") && ($.level = \"ERROR\") }"
        threshold = 5
        period    = 300
      }
    }
    error_message = "The nested pattern and alarm threshold overrides must affect only inventory and inherit the group log name and period."
  }

  assert {
    condition = length([
      for filter in values(aws_cloudwatch_log_metric_filter.monitor) : filter
      if filter.log_group_name == "aws/spans" && strcontains(filter.pattern, "\"payments\"") &&
      strcontains(filter.pattern, "\"eks:eks-apps/prod\"")
    ]) == 1
    error_message = "Only payments should inherit the span rule, with its service and environment in the pattern."
  }

  assert {
    condition = {
      for alarm in values(awscc_cloudwatch_log_alarm.monitor) :
      alarm.scheduled_query_configuration.log_group_identifiers[0] => alarm.scheduled_query_configuration.query_string
      } == {
      "/apps/prod/backend"                                               = "filter service = \"inventory\" | fields event"
      "arn:aws:logs:us-east-1:123456789012:log-group:/apps/prod/backend" = "filter service = \"payments\" | fields event"
    }
    error_message = "Each member's query must use its rendered service identity in the log group and query."
  }

  assert {
    condition     = aws_cloudwatch_log_metric_filter.monitor[jsonencode(["eks:eks-apps/prod/inventory", "backend", "stock_updates"])].log_group_name == "/apps/prod/inventory"
    error_message = "The service token in a log group name must resolve to that group member's name."
  }

  assert {
    condition = alltrue([
      for alarm in values(awscc_cloudwatch_log_alarm.monitor) :
      alarm.scheduled_query_configuration.aggregation_expression == "count(*)" &&
      alarm.scheduled_query_configuration.schedule_configuration.schedule_expression == "rate(1 minute)"
    ])
    error_message = "An inherited query without overrides must count events every minute."
  }

  assert {
    condition = anytrue([
      for widget in jsondecode(aws_cloudwatch_dashboard.fleet["backend"].dashboard_body).widgets :
      try(widget.type == "alarm" && contains(widget.properties.alarms, output.alarm_arns["eks:eks-apps/prod/payments"].error_events), false)
    ])
    error_message = "The fleet dashboard must include its inherited query alarms."
  }
}

run "group_rejects_duplicate_rule_keys" {
  command = plan

  variables {
    monitor_groups = [{
      name = "backend"
      log_filters = {
        errors = {
          log_filter = { log_group_name = "/apps/{service_name}", pattern = "ERROR" }
        }
      }
      span_filters = {
        errors = {
          span_filter = { status = "ERROR" }
        }
      }
      monitors = []
    }]
  }

  expect_failures = [var.monitor_groups]
}

run "same_named_eks_members_get_distinct_telemetry_alarms" {
  command = plan

  variables {
    monitor_groups = [{
      name = "backend"
      log_filters = {
        errors = {
          log_filter = { log_group_name = "/apps/blue/checkout", pattern = "ERROR" }
        }
      }
      monitors = [
        {
          service_name = "checkout"
          type         = "eks"
          cluster_name = "eks-apps"
          namespace    = "blue"
          monitors = [{
            name        = "REQUEST LATENCY"
            target_name = "lat_eks_service_requests_apm"
            priority    = 2
          }]
        },
        {
          service_name = "checkout"
          type         = "eks"
          cluster_name = "eks-apps"
          namespace    = "green"
          monitors = [{
            key        = "errors"
            log_filter = { log_group_name = "/apps/green/checkout" }
          }]
        }
      ]
    }]
  }

  assert {
    condition = (
      output.alarm_names["eks:eks-apps/blue/checkout"].lat_eks_service_requests_apm == "[P2] [platform] [prod] [checkout] REQUEST LATENCY - eks - production" &&
      output.alarm_names["eks:eks-apps/blue/checkout"].errors != output.alarm_names["eks:eks-apps/green/checkout"].errors &&
      length(aws_cloudwatch_metric_alarm.monitor) == 3 &&
      length(data.aws_caller_identity.telemetry) == 1
    )
    error_message = "Same-named EKS group members must get distinct telemetry alarm names while retaining the legacy APM name and a plan-known caller identity lookup."
  }

  assert {
    condition = {
      for key, filter in aws_cloudwatch_log_metric_filter.monitor : jsondecode(key)[0] => {
        log_group = filter.log_group_name
        period    = aws_cloudwatch_metric_alarm.monitor[output.alarm_names[jsondecode(key)[0]].errors].period
      }
      } == {
      "eks:eks-apps/blue/checkout"  = { log_group = "/apps/blue/checkout", period = 60 }
      "eks:eks-apps/green/checkout" = { log_group = "/apps/green/checkout", period = 60 }
    }
    error_message = "Each same-named member must use its own log group and the default 60-second count period."
  }
}

run "lambda_span_filter_inherits_apm_identity" {
  command = plan

  variables {
    services = {
      checkout = {
        resource_type = "lambda_function"
        resource = {
          lambda = { function_name = "checkout" }
        }
        monitors = {
          failed_requests = {
            span_filter = { status = "ERROR" }
          }
        }
      }
    }
  }

  assert {
    condition = one([
      for filter in values(aws_cloudwatch_log_metric_filter.monitor) :
      filter.log_group_name == "aws/spans" &&
      strcontains(filter.pattern, "\"checkout\"") &&
      strcontains(filter.pattern, "\"lambda:default\"")
    ])
    error_message = "A Lambda span rule must inherit its function name and the existing APM environment."
  }
}

run "group_rejects_ambiguous_shared_log_scope" {
  command = plan

  variables {
    monitor_groups = [{
      name = "backend"
      log_filters = {
        errors = {
          log_filter = { log_group_name = "/apps/shared", pattern = "ERROR" }
        }
      }
      insights_queries = {
        errors_query = {
          insights_query = {
            log_group_identifiers    = ["/apps/shared"]
            query_string             = "filter level = \"ERROR\""
            scheduled_query_role_arn = "arn:aws:iam::123456789012:role/CloudWatchLogAlarmQuery"
          }
        }
      }
      monitors = [
        { service_name = "inventory", type = "custom", monitors = [] },
        {
          service_name = "payments"
          type         = "custom"
          monitors = [
            {
              key        = "errors"
              log_filter = { pattern = "WARN" }
            },
            {
              key = "errors_query"
              insights_query = {
                log_group_identifiers = [
                  "arn:aws:logs:us-east-1:123456789012:log-group:/apps/shared",
                  "/apps/payments"
                ]
                query_string = "filter level = \"WARN\""
              }
            }
          ]
        }
      ]
    }]
  }

  expect_failures = [aws_cloudwatch_log_metric_filter.monitor, awscc_cloudwatch_log_alarm.monitor]
}

run "service_rejects_multiple_sources_and_missing_span_identity" {
  command = plan

  variables {
    services = {
      checkout = {
        resource_type = "lambda_function"
        resource = {
          lambda = { function_name = "checkout" }
        }
        monitors = {
          multiple_sources = {
            preset     = "lat_lambda_service_requests_apm"
            log_filter = { log_group_name = "/apps/checkout", pattern = "ERROR" }
          }
          token_in_pattern = {
            log_filter = { log_group_name = "/apps/checkout", pattern = "{ $.service = \"{service_name}\" }" }
          }
        }
      }
      custom = {
        resource_type = "custom"
        resource = {
          dimensions = { Service = "custom" }
        }
        monitors = {
          missing_environment = {
            span_filter = { status = "ERROR" }
          }
        }
      }
    }
  }

  expect_failures = [
    aws_cloudwatch_log_metric_filter.monitor["[\"lambda:checkout\",null,\"multiple_sources\"]"],
    aws_cloudwatch_log_metric_filter.monitor["[\"lambda:checkout\",null,\"token_in_pattern\"]"],
    aws_cloudwatch_log_metric_filter.monitor["[\"custom:custom\",null,\"missing_environment\"]"]
  ]
}

run "service_rejects_invalid_insights_schedule_and_window" {
  command = plan

  variables {
    services = {
      checkout = {
        resource_type = "lambda_function"
        resource = {
          lambda = { function_name = "checkout" }
        }
        monitors = {
          native_query = {
            insights_query = {
              log_group_identifiers    = ["/apps/checkout"]
              query_string             = "filter level = \"ERROR\""
              scheduled_query_role_arn = "arn:aws:iam::123456789012:role/CloudWatchLogAlarmQuery"
            }
            period              = 90
            evaluation_periods  = 1
            datapoints_to_alarm = 2
          }
        }
      }
    }
  }

  expect_failures = [awscc_cloudwatch_log_alarm.monitor]
}

run "count_filters_reject_high_resolution_periods" {
  command = plan

  variables {
    services = {
      checkout = {
        resource_type = "lambda_function"
        resource = {
          lambda = { function_name = "checkout" }
        }
        monitors = {
          fast_logs = {
            log_filter = { log_group_name = "/apps/checkout", pattern = "ERROR" }
            period     = 30
          }
          fast_spans = {
            span_filter    = { status = "ERROR" }
            period         = 30
            dashboard_only = true
          }
        }
      }
    }
  }

  expect_failures = [
    aws_cloudwatch_log_metric_filter.monitor["[\"lambda:checkout\",null,\"fast_logs\"]"],
    aws_cloudwatch_log_metric_filter.monitor["[\"lambda:checkout\",null,\"fast_spans\"]"]
  ]
}
