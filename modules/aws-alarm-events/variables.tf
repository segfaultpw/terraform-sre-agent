variable "webhook_url" {
  type        = string
  description = <<-EOT
    Your organization's CloudWatch webhook URL, from SRE Agent under
    Integrations, Webhooks.

    The URL is a secret: anyone who holds it can post alerts to your
    organization. Pass it from a secret store, never from a committed file.
    Terraform keeps it in its state, so protect the state as you protect the
    secret.
  EOT
  sensitive   = true

  validation {
    condition     = can(regex("^https://[^[:space:]]+$", var.webhook_url))
    error_message = "webhook_url must be an https:// URL."
  }
}

variable "name" {
  type        = string
  description = "Name of the EventBridge rule and of the SNS topic."
  default     = "sre-agent-alarm-events"

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,64}$", var.name))
    error_message = "name must be 1 to 64 letters, digits, hyphens or underscores (an SNS topic name takes no other character)."
  }
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to the rule and the topic."
  default     = {}
}
