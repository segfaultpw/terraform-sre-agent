# aws-alarm-events

CloudWatch alarm state changes, pushed to SRE Agent instead of polled.

CloudWatch sends every alarm state change to EventBridge. This module creates a
rule that forwards them to an SNS topic, whose HTTPS subscription is your
organization's CloudWatch webhook. **It grants SRE Agent no permission**, and the
role SRE Agent assumes needs none for this. AWS charges its SNS HTTPS delivery
price for the events.

## Usage

```hcl
module "sre_agent_alarm_events" {
  source = "github.com/segfaultpw/terraform-sre-agent//modules/aws-alarm-events?ref=v4.17.0"

  webhook_url = var.webhook_url # sensitive: from your secret store
}
```

Then set **Alarm state changes** on the CloudWatch Metrics source in SRE Agent
(Settings, Data sources) to *Close alerts* or *Open and close alerts*. Until you
do, the source keeps reading alarms the way it did.

Deploy one instance per region, in the region the source reads (its first
region). Alarms you already send to the webhook through SNS alarm actions keep
working, and a delivery through both paths is one alert.

See [`examples/aws-push-sources`](../../examples/aws-push-sources).

## The webhook URL is a secret

Anyone who holds it can post alerts to your organization. Pass it from a secret
store (`TF_VAR_webhook_url` filled from it, or a data source of your secret
manager), never from a committed file. The variable is marked sensitive and no
output holds it, but **Terraform keeps it in the state**, so protect the state
like the secret. The subscription also shows it to whoever may read SNS
subscriptions in your account.

## What it creates

| Resource | What it does, and why |
|---|---|
| EventBridge rule (default bus) | Matches `aws.cloudwatch` `CloudWatch Alarm State Change`, except alarms named `TargetTracking-*`, which Auto Scaling creates and which change state all day. |
| Rule target | The whole event, unchanged, to the topic. |
| SNS topic | The delivery point SRE Agent knows your events by. |
| Topic policy | Lets `events.amazonaws.com` call `sns:Publish` on the topic, only for this rule (`aws:SourceArn`). It replaces the topic's default policy; your own identities in the account keep the access their IAM policies give them. |
| HTTPS subscription | To your webhook, raw message delivery **off**: a raw delivery carries no signature and cannot be proven. SRE Agent confirms the subscription by itself. |

**Do not narrow the rule by alarm name.** A change the rule hides reads, in SRE
Agent, as push not working, and it goes back to reading every 2 minutes.

## The topic must belong to your organization

SRE Agent believes a delivery no further than it can prove it: the topic must be
in an AWS account you connected (a data source or connector), or be on your
organization's list of SNS topics. If you list topics, add this one (output
`topic_arn`).

If your webhook verification refuses unproven deliveries, the subscription
confirmation must prove too: do that **before** `terraform apply`, or the
subscription stays unconfirmed and the apply fails. The topic's ARN is known in
advance: `arn:aws:sns:<region>:<account>:<name>`.

## After applying

The source says *Waiting for the first event* until an alarm changes state. If
nothing arrives, look at the rule's `FailedInvocations` metric and the topic's
`NumberOfNotificationsFailed` metric in CloudWatch.

## Inputs

| Name | Type | Default | Required |
|---|---|---|:--:|
| `webhook_url` | `string` (sensitive) | | yes |
| `name` | `string` | `"sre-agent-alarm-events"` | no |
| `tags` | `map(string)` | `{}` | no |

## Outputs

| Name | Description |
|---|---|
| `topic_arn` | ARN of the SNS topic |
| `rule_arn` | ARN of the EventBridge rule |
