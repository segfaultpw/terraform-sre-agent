variable "region" {
  type        = string
  description = "Region your CloudWatch Metrics source in SRE Agent reads."
  default     = "us-east-1"
}

variable "external_id" {
  type        = string
  description = "ExternalId from the SRE Agent data-source settings page."
}

variable "trusted_principal_arn" {
  type        = string
  description = "SRE Agent platform principal, from the setup guide."
}

variable "cloudtrail_log_bucket_arn" {
  type        = string
  description = "ARN of the bucket your trail delivers to, such as arn:aws:s3:::example-trail-logs."
}

variable "cloudtrail_log_prefix" {
  type        = string
  description = "The trail's S3 key prefix, empty when it has none."
  default     = ""
}

variable "webhook_url" {
  type        = string
  description = "CloudWatch webhook URL from SRE Agent. A secret: pass it from a secret store."
  sensitive   = true
}
