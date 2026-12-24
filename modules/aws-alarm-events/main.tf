/**
 * CloudWatch alarm state changes pushed to SRE Agent through EventBridge.
 *
 * CloudWatch sends every alarm state change to EventBridge. A rule forwards them
 * to an SNS topic whose HTTPS subscription is your organization's CloudWatch
 * webhook. Nothing here grants SRE Agent any permission: AWS delivers to the URL.
 *
 * Deploy one instance in the region your CloudWatch Metrics source reads.
 */

resource "aws_sns_topic" "this" {
  name = var.name
  tags = var.tags
}

# Do not narrow the pattern by alarm name: a change the rule hides reads, in SRE Agent, as push not
# working. TargetTracking- alarms belong to Auto Scaling and change state all day.
resource "aws_cloudwatch_event_rule" "this" {
  name        = var.name
  description = "CloudWatch alarm state changes, forwarded to SRE Agent"

  event_pattern = jsonencode({
    source        = ["aws.cloudwatch"]
    "detail-type" = ["CloudWatch Alarm State Change"]
    detail = {
      alarmName = [{ "anything-but" = { prefix = "TargetTracking-" } }]
    }
  })

  tags = var.tags
}

resource "aws_cloudwatch_event_target" "this" {
  rule      = aws_cloudwatch_event_rule.this.name
  target_id = "sre-agent"
  arn       = aws_sns_topic.this.arn
}

resource "aws_sns_topic_policy" "this" {
  arn = aws_sns_topic.this.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sns:Publish"
      Resource  = aws_sns_topic.this.arn
      Condition = {
        ArnEquals = { "aws:SourceArn" = aws_cloudwatch_event_rule.this.arn }
      }
    }]
  })
}

# Raw message delivery stays off: a raw delivery carries no signature, so SRE Agent could not prove
# that it came from your topic. SRE Agent answers the confirmation request by itself.
resource "aws_sns_topic_subscription" "this" {
  topic_arn              = aws_sns_topic.this.arn
  protocol               = "https"
  endpoint               = var.webhook_url
  raw_message_delivery   = false
  endpoint_auto_confirms = true
}
