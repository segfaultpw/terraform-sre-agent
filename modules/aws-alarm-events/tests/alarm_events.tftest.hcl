# The rule, topic, policy and subscription SRE Agent's AWS integration guide describes for alarm push.

mock_provider "aws" {}

override_resource {
  target = aws_sns_topic.this
  values = {
    arn = "arn:aws:sns:us-east-1:111122223333:sre-agent-alarm-events"
  }
}

override_resource {
  target = aws_cloudwatch_event_rule.this
  values = {
    arn = "arn:aws:events:us-east-1:111122223333:rule/sre-agent-alarm-events"
  }
}

variables {
  webhook_url = "https://sreagent.app/webhooks/cloudwatch/example-token"
}

run "the_rule_matches_every_alarm_state_change_but_target_tracking" {
  command = apply

  assert {
    condition = jsonencode(jsondecode(aws_cloudwatch_event_rule.this.event_pattern)) == jsonencode({
      detail        = { alarmName = [{ "anything-but" = { prefix = "TargetTracking-" } }] }
      "detail-type" = ["CloudWatch Alarm State Change"]
      source        = ["aws.cloudwatch"]
    })
    error_message = "the event pattern differs from the documented one"
  }

  assert {
    condition     = aws_cloudwatch_event_target.this.rule == aws_cloudwatch_event_rule.this.name && aws_cloudwatch_event_target.this.arn == aws_sns_topic.this.arn && aws_cloudwatch_event_target.this.target_id == "sre-agent" && aws_cloudwatch_event_target.this.input == null && aws_cloudwatch_event_target.this.input_path == null && length(aws_cloudwatch_event_target.this.input_transformer) == 0
    error_message = "the rule must send the whole event to the topic"
  }
}

run "only_the_rule_may_publish_through_events" {
  command = apply

  assert {
    condition = jsonencode(jsondecode(aws_sns_topic_policy.this.policy)) == jsonencode({
      Statement = [{
        Action    = "sns:Publish"
        Condition = { ArnEquals = { "aws:SourceArn" = "arn:aws:events:us-east-1:111122223333:rule/sre-agent-alarm-events" } }
        Effect    = "Allow"
        Principal = { Service = "events.amazonaws.com" }
        Resource  = "arn:aws:sns:us-east-1:111122223333:sre-agent-alarm-events"
      }]
      Version = "2012-10-17"
    })
    error_message = "the topic policy must allow events.amazonaws.com to publish, for this rule only"
  }

  assert {
    condition     = aws_sns_topic_policy.this.arn == aws_sns_topic.this.arn
    error_message = "the policy is attached to another topic"
  }
}

run "the_subscription_is_signed_https" {
  command = apply

  assert {
    condition     = aws_sns_topic_subscription.this.protocol == "https" && aws_sns_topic_subscription.this.raw_message_delivery == false
    error_message = "the subscription must be HTTPS with raw message delivery off: a raw delivery carries no signature"
  }

  assert {
    condition     = nonsensitive(aws_sns_topic_subscription.this.endpoint == var.webhook_url) && aws_sns_topic_subscription.this.topic_arn == aws_sns_topic.this.arn && aws_sns_topic_subscription.this.endpoint_auto_confirms
    error_message = "the subscription must deliver this topic to the webhook, which confirms it"
  }

  assert {
    condition     = output.topic_arn == aws_sns_topic.this.arn && output.rule_arn == aws_cloudwatch_event_rule.this.arn
    error_message = "the outputs must be the topic and rule ARNs"
  }
}

run "name_and_tags_reach_the_rule_and_topic" {
  command = apply

  variables {
    name = "alarms-to-sre-agent"
    tags = { Team = "platform" }
  }

  assert {
    condition     = aws_sns_topic.this.name == "alarms-to-sre-agent" && aws_cloudwatch_event_rule.this.name == "alarms-to-sre-agent" && aws_sns_topic.this.tags["Team"] == "platform" && aws_cloudwatch_event_rule.this.tags["Team"] == "platform"
    error_message = "name and tags must reach the rule and the topic"
  }
}

run "a_plain_http_webhook_is_refused" {
  command = plan

  variables {
    webhook_url = "http://sreagent.app/webhooks/cloudwatch/example-token"
  }

  expect_failures = [var.webhook_url]
}

run "a_name_the_topic_would_refuse_is_refused" {
  command = plan

  variables {
    name = "alarms.to.sre-agent"
  }

  expect_failures = [var.name]
}
