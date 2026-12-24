# Both push sources of SRE Agent's AWS integration: CloudWatch alarm state changes arrive through
# EventBridge, and the hourly CloudTrail sweep reads your trail's log files from its bucket.

terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

# The region your CloudWatch Metrics source reads: alarm events are regional. For another region,
# add another provider alias and another instance of the alarm events module.
provider "aws" {
  region = var.region
}

module "sre_agent_readonly" {
  # Relative path so this example is validated in CI. When you copy it, use the
  # published module and pin a version:
  #   source = "github.com/segfaultpw/terraform-sre-agent//modules/aws-readonly?ref=v4.17.0"
  source = "../../modules/aws-readonly"

  external_id           = var.external_id
  trusted_principal_arn = var.trusted_principal_arn

  # Name the same bucket, prefix and organization id on the CloudTrail source in SRE Agent.
  cloudtrail_log_bucket_arn = var.cloudtrail_log_bucket_arn
  cloudtrail_log_prefix     = var.cloudtrail_log_prefix

  # For an organization trail:
  # cloudtrail_organization_id = "o-a1b2c3d4e5"

  # For an encrypted trail (the key policy must allow the role too, see the module README):
  # cloudtrail_log_kms_key_arns = ["arn:aws:kms:us-east-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
}

module "sre_agent_alarm_events" {
  #   source = "github.com/segfaultpw/terraform-sre-agent//modules/aws-alarm-events?ref=v4.17.0"
  source = "../../modules/aws-alarm-events"

  # A secret: pass it from your secret store (TF_VAR_webhook_url or a secrets data source).
  webhook_url = var.webhook_url
}

output "role_arn" {
  description = "Paste into the AWS data source in SRE Agent."
  value       = module.sre_agent_readonly.role_arn
}

output "alarm_events_topic_arn" {
  description = "The topic SRE Agent receives alarm events from."
  value       = module.sre_agent_alarm_events.topic_arn
}
