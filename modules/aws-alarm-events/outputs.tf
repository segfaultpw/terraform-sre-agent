output "topic_arn" {
  description = "ARN of the SNS topic. Add it to SRE Agent's list of SNS topics if your organization lists them."
  value       = aws_sns_topic.this.arn
}

output "rule_arn" {
  description = "ARN of the EventBridge rule."
  value       = aws_cloudwatch_event_rule.this.arn
}
