variable "external_id" {
  type        = string
  description = <<-EOT
    The ExternalId SRE Agent generated for your organization. Find it on the
    data-source settings page when configuring an AWS connection.

    Do not invent your own: the platform sends the value it generated, and a
    mismatch means every AssumeRole is denied. A shared or guessable value
    removes the confused-deputy protection this condition exists for.

    It identifies your organization to the role's trust policy: it is not a
    credential and it never changes. The module writes it only into the trust
    policy's condition, so it is not broadcast to everyone who can call
    iam:GetRole or iam:ListRoles through the role's description or tags. It is
    not marked sensitive: Terraform would still print the trust policy in a
    plan, so the mark would only suggest a protection it does not give.
  EOT

  validation {
    condition     = length(var.external_id) >= 16
    error_message = "external_id looks too short to be the generated value; copy it from the settings page."
  }
}

variable "trusted_principal_arn" {
  type        = string
  description = <<-EOT
    The SRE Agent platform principal allowed to assume this role.

    Shown alongside your ExternalId on the same settings page. It is the same
    for every customer and is useless on its own: without the matching
    ExternalId, AssumeRole is denied.
  EOT

  validation {
    condition     = can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(role|user)/", var.trusted_principal_arn))
    error_message = "trusted_principal_arn must be an IAM role or user ARN."
  }
}

variable "role_name" {
  type        = string
  description = "Name of the role SRE Agent assumes."
  default     = "sre-agent-readonly"
}

variable "policy_name" {
  type        = string
  description = "Name of the customer-managed policy attached to the role."
  default     = "sre-agent-readonly"
}

variable "optional_policy_name" {
  type        = string
  description = <<-EOT
    Name of the customer-managed policy that holds the image pull and CloudTrail
    log file grants. Created only when `enable_image_pull` is true or
    `cloudtrail_log_bucket_arn` is set. Null (the default) means
    `<policy_name>-optional`.
  EOT
  default     = null
}

variable "logs_policy_name" {
  type        = string
  description = <<-EOT
    Name of the second customer-managed policy that holds the CloudWatch Logs
    reads when `log_group_arns` is set. Not created otherwise.
  EOT
  default     = "sre-agent-readonly-logs"
}

variable "max_session_duration" {
  type        = number
  description = <<-EOT
    Maximum session length in seconds. The product requests one hour by
    default and re-assumes as needed, so there is no reason to raise this.
  EOT
  default     = 3600

  validation {
    condition     = var.max_session_duration >= 900 && var.max_session_duration <= 43200
    error_message = "max_session_duration must be between 900 and 43200 seconds."
  }
}

variable "permissions_boundary_arn" {
  type        = string
  description = "Optional permissions boundary to attach to the role."
  default     = null
}

variable "tags" {
  type        = map(string)
  description = "Tags applied to the role and policy."
  default     = {}
}

# --- CloudTrail log files from your bucket -------------------------------------
# Nothing is granted unless the bucket is named.

variable "cloudtrail_log_bucket_arn" {
  type        = string
  description = <<-EOT
    ARN of the S3 bucket your CloudTrail trail delivers to, for example
    `arn:aws:s3:::example-trail-logs`. Null (the default) grants nothing.

    Set it so SRE Agent's hourly security sweep and FinOps creator lookup read the
    delivered log files instead of asking `LookupEvents` page by page. It grants
    `s3:ListBucket` on the bucket, limited to this account's CloudTrail folder, and
    `s3:GetObject` on the objects in that folder. This is the one exception to
    "object contents stay unreadable", and it covers that folder only. Name the
    same bucket, prefix and organization id on the CloudTrail source in SRE Agent.
  EOT
  default     = null

  validation {
    condition = var.cloudtrail_log_bucket_arn == null ? true : (
      can(regex("^arn:aws(-cn|-us-gov)?:s3:::[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.cloudtrail_log_bucket_arn)) &&
      !strcontains(var.cloudtrail_log_bucket_arn, "..")
    )
    error_message = "cloudtrail_log_bucket_arn must be the ARN of one bucket, such as arn:aws:s3:::example-trail-logs: no wildcard and no object path."
  }
}

variable "cloudtrail_log_prefix" {
  type        = string
  description = <<-EOT
    The trail's S3 key prefix, the part before `AWSLogs/`, without a leading or
    trailing slash. Empty (the default) when the trail has none.
  EOT
  default     = ""
  nullable    = false

  # `*` is refused although S3 keys may hold it: in a policy it would be a wildcard.
  validation {
    condition = var.cloudtrail_log_prefix == "" || (
      can(regex("^[A-Za-z0-9!_.'()/-]{1,200}$", var.cloudtrail_log_prefix)) &&
      !startswith(var.cloudtrail_log_prefix, "/") &&
      !endswith(var.cloudtrail_log_prefix, "/") &&
      !strcontains(var.cloudtrail_log_prefix, "//") &&
      !strcontains(var.cloudtrail_log_prefix, "..")
    )
    error_message = "cloudtrail_log_prefix must be at most 200 of A-Z a-z 0-9 ! _ . ' ( ) / -, with no leading or trailing slash, no // and no .."
  }
}

variable "cloudtrail_organization_id" {
  type        = string
  description = <<-EOT
    Your AWS organization id (`o-...`), for an organization trail only: its files
    are delivered under `AWSLogs/<organization id>/<account>/CloudTrail/`. Null
    (the default) for a trail of one account.
  EOT
  default     = null

  validation {
    condition     = var.cloudtrail_organization_id == null ? true : can(regex("^o-[a-z0-9]{10,32}$", var.cloudtrail_organization_id))
    error_message = "cloudtrail_organization_id must be an AWS organization id such as o-a1b2c3d4e5."
  }
}

variable "cloudtrail_log_kms_key_arns" {
  type        = list(string)
  description = <<-EOT
    For an encrypted trail, the ARNs of its KMS keys (at most 10): the role gets
    `kms:Decrypt` on these keys only. The key policy must allow the role too, which
    this module does not change; see the README. Empty (the default) grants
    nothing.
  EOT
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for a in var.cloudtrail_log_kms_key_arns : can(regex("^arn:aws(-cn|-us-gov)?:kms:[a-z0-9-]+:[0-9]{12}:key/[A-Za-z0-9-]+$", a))
    ])
    error_message = "Every cloudtrail_log_kms_key_arns entry must be a key ARN such as arn:aws:kms:us-east-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab: not an alias, no wildcard."
  }

  # The statements share a managed policy, which AWS limits to 6,144 characters.
  validation {
    condition     = length(var.cloudtrail_log_kms_key_arns) <= 10
    error_message = "cloudtrail_log_kms_key_arns takes at most 10 keys."
  }
}

# --- Service groups ---------------------------------------------------------
# Grouped rather than one toggle per service: at this breadth a per-service list
# is unreviewable, and these groups match how people reason about what they are
# willing to expose.
#
# Turning one off is safe: the feature that needs it degrades to "no data"
# rather than erroring. That is worth knowing, because an empty page and a
# missing permission look identical in this product. If something reads as
# empty, check the policy before concluding there is nothing to report.

variable "enable_compute" {
  type        = bool
  description = <<-EOT
    EC2 (instances, EBS volumes, EIPs, snapshots, AMIs, security groups,
    subnets, VPCs), Auto Scaling, ECS, EKS, Lambda, Elastic Beanstalk, Batch.

    Capacity planning and most FinOps waste detectors are built on this group.
  EOT
  default     = true
}

variable "enable_storage" {
  type        = bool
  description = <<-EOT
    S3 bucket configuration, EFS, FSx and Backup.

    Configuration only: lifecycle rules, storage class, tags, versioning: the
    things that turn "you have 400 buckets" into "this one has no lifecycle
    rule". Bucket *listing* is included because inventory needs it;
    `s3:GetObject` is not, so object contents stay unreadable. The one exception
    is opt-in: `cloudtrail_log_bucket_arn` lets the role read your trail's log
    files for this account, and nothing else.
  EOT
  default     = true
}

variable "enable_databases" {
  type        = bool
  description = <<-EOT
    RDS, DynamoDB, ElastiCache, Redshift and MemoryDB metadata and sizing.

    No data-plane reads: `DescribeTable` tells you a table's capacity mode,
    `GetItem` would tell you what is in it and is absent.
  EOT
  default     = true
}

variable "enable_streaming" {
  type        = bool
  description = <<-EOT
    Kinesis, Firehose, SQS, SNS, MSK and EventBridge.

    Stream and queue shape, not payloads: `DescribeStream` but not
    `GetRecords`, `GetQueueAttributes` but not `ReceiveMessage`.
  EOT
  default     = true
}

variable "enable_networking" {
  type        = bool
  description = <<-EOT
    Load balancers, Route 53, CloudFront, Direct Connect, Global Accelerator and
    ACM: how traffic reaches a workload, and where "the service is down" is
    usually first visible.

    ACM certificates are listed and described so their expiry can be watched
    before it takes an endpoint down. The private key is never reachable:
    `acm:ExportCertificate` is absent.
  EOT
  default     = true
}

variable "enable_waf_read" {
  type        = bool
  description = <<-EOT
    Deprecated: has no effect since 4.0 and will be removed in 5.0. SRE Agent no
    longer reads WAF or API Gateway. Kept so a module call that still sets it
    keeps planning; delete the argument at your leisure. Setting it to true
    raises a warning and grants nothing.
  EOT
  default     = false
}

variable "enable_apigateway_read" {
  type        = bool
  description = <<-EOT
    Deprecated: has no effect since 4.0 and will be removed in 5.0. SRE Agent no
    longer reads WAF or API Gateway. Kept so a module call that still sets it
    keeps planning; delete the argument at your leisure. Setting it to true
    raises a warning and grants nothing.
  EOT
  default     = false
}

variable "enable_observability" {
  type        = bool
  description = <<-EOT
    CloudWatch metrics and alarms, CloudWatch Logs (including Insights
    queries), X-Ray traces, CloudTrail and AWS Health.

    Without CloudWatch nothing is ever "idle" or "oversized", because there is
    no utilization to judge it by.

    The Logs actions here apply to every log group in the account. To limit
    them to chosen groups (and so keep a sensitive one unreadable), set
    `log_group_arns`.
  EOT
  default     = true
}

variable "enable_cost" {
  type        = bool
  description = <<-EOT
    Cost Explorer, Budgets, Pricing, Savings Plans, Compute Optimizer and Cost
    Optimization Hub.

    This is the difference between estimating savings from a hard-coded price
    list and reporting what the account is actually billed. Compute Optimizer
    in particular is AWS's own rightsizing analysis, which is stronger evidence
    than inferring from CPU alone.

    Note that Cost Explorer and Pricing API calls are themselves billed per
    request.
  EOT
  default     = true
}

variable "enable_governance" {
  type        = bool
  description = <<-EOT
    Resource tagging, Resource Groups, AWS Config, Organizations and Service
    Quotas.

    The tagging API resolves ownership across every service at once, instead of
    asking each one separately and missing whatever neither side knows about.
  EOT
  default     = true
}

variable "enable_identity_read" {
  type        = bool
  description = <<-EOT
    IAM read: turns a CloudTrail entry from "some principal" into "this role",
    which is the difference between a timeline and an explanation.

    Exposes your principal inventory (names, attached policies, last-used),
    though no credentials. Its own toggle for anyone who would rather it did
    not.
  EOT
  default     = true
}

variable "enable_verification" {
  type        = bool
  description = <<-EOT
    iam:SimulatePrincipalPolicy, scoped to this role's own ARN, so the
    product's Verify button can ask IAM "does this role allow what the app
    derived?" and answer with evidence instead of "unverified".

    Read-only, and it can simulate nothing but the role it rides on. Refuse it
    and everything else keeps working; the app just can no longer tell you
    whether it does.
  EOT
  default     = true
}

variable "enable_inventory" {
  type        = bool
  description = <<-EOT
    SSM inventory, Secrets Manager metadata, ECR and Step Functions: existence
    and configuration of things the other groups do not name.

    Secrets are listed and described, never read: `GetSecretValue` is absent,
    as is `ssm:GetParameter`.
  EOT
  default     = true
}

variable "enable_bedrock" {
  type        = bool
  description = <<-EOT
    Bedrock model access, only if you point SRE Agent's AI provider at Bedrock
    in your own account.

    Off by default, and the one group here that is not read-only: `InvokeModel`
    bills you directly. Most deployments use the platform's configured provider
    instead.
  EOT
  default     = false
}

variable "log_group_arns" {
  type        = list(string)
  description = <<-EOT
    Limits what SRE Agent can read from CloudWatch Logs to these log groups.
    Null (the default) keeps today's behaviour: the Logs read actions apply to
    every log group in the account.

    Each entry is a log group ARN, for example
    `arn:aws:logs:us-east-1:111122223333:log-group:/aws/lambda/checkout`. A
    trailing `:*` is accepted and ignored, and the group's streams are covered
    automatically. IAM wildcards work inside the name and in the Region and
    account parts, so `arn:aws:logs:*:111122223333:log-group:/prod/*` covers every
    group under `/prod/` in every Region.

    When set, the Logs reads move out of the main policy into a second policy
    (`logs_policy_name`) that is created and attached only in this case.
    `logs:FilterLogEvents`, `logs:StartQuery`, `logs:GetQueryResults`,
    `logs:GetLogEvents`, `logs:GetLogGroupFields` and the other `Describe*`,
    `Get*` and `List*` actions that take a log group apply to the listed groups
    only. Two actions the product calls take no resource and stay account-wide:
    `logs:DescribeLogGroups` (the names of your other log groups remain visible
    to SRE Agent, their contents do not) and `logs:StopQuery`. Every other Logs
    action that names no log group is not granted while this is set.

    A request against a log group you did not list is denied (AccessDenied). A
    Logs Insights query names its groups together, so a query that names even one
    unlisted group is refused as a whole. The product's Verify button may show
    the scoped Logs actions as not granted until it checks them against the
    groups you listed.

    The second policy holds at most 6,144 characters without whitespace, which
    AWS enforces. Each entry costs twice its ARN length plus 8 characters (the
    group and its streams), about 5,850 characters in all, which is about 28
    ARNs of 100 characters. A longer list is refused at plan time: use name
    wildcards (`log-group:/prod/*`) instead of listing every group. Has no effect
    when `enable_observability` is false. An empty list is refused, because it
    would read as "no logs" while meaning nothing different from null; use null,
    or turn `enable_observability` off.

    Changing this from null to a list removes the account-wide Logs access from
    the policy, so every search of a group you did not list is denied.
  EOT
  default     = null

  validation {
    condition     = var.log_group_arns == null ? true : length(var.log_group_arns) > 0
    error_message = "log_group_arns must be null (every log group) or a non-empty list of log group ARNs."
  }

  validation {
    condition = var.log_group_arns == null ? true : alltrue([
      for a in var.log_group_arns : can(regex("^arn:aws[a-z-]*:logs:[^:]+:[^:]+:log-group:[^:]+(:\\*)?$", a))
    ])
    error_message = "Every log_group_arns entry must be a log group ARN such as arn:aws:logs:us-east-1:111122223333:log-group:/aws/lambda/checkout (IAM wildcards allowed, an optional trailing :* is fine)."
  }

  # The second policy is 294 characters of fixed text plus, for each ARN, the group and its
  # streams: 2 * length + 8. AWS refuses a managed policy above 6,144 characters.
  validation {
    condition = var.log_group_arns == null ? true : !alltrue([
      for a in var.log_group_arns : can(regex("^arn:aws[a-z-]*:logs:[^:]+:[^:]+:log-group:[^:]+(:\\*)?$", a))
      ]) ? true : sum(concat([0], [
        for a in var.log_group_arns : 2 * length(regex("^arn:aws[a-z-]*:logs:[^:]+:[^:]+:log-group:[^:]+", a)) + 8
    ])) <= 5850
    error_message = "log_group_arns is too long for one IAM policy (6,144 characters without whitespace; each ARN costs twice its length plus 8, 5,850 in all). Use name wildcards such as arn:aws:logs:us-east-1:111122223333:log-group:/prod/* instead of listing every group."
  }
}

variable "enable_prometheus" {
  type        = bool
  description = <<-EOT
    Amazon Managed Prometheus: `aps:QueryMetrics`, `aps:GetLabels`,
    `aps:GetSeries`, `aps:GetMetricMetadata` and `aps:ListRules`, so SRE Agent can
    run PromQL against your workspaces and read their alerting rules with this
    role instead of a separate credential.

    Read-only, and there is no write action in this group. Off by default,
    because most accounts have no workspace. By default it covers every
    workspace the role can see; set `prometheus_workspace_arns` to limit it.
  EOT
  default     = false
}

variable "prometheus_workspace_arns" {
  type        = list(string)
  description = <<-EOT
    Limits the Prometheus group to these workspaces. Null (the default) means
    every workspace (`*`). Each entry is a workspace ARN, for example
    `arn:aws:aps:us-east-1:111122223333:workspace/ws-0123abcd`, or `*`.
    Only used when `enable_prometheus` is true.
  EOT
  default     = null

  validation {
    condition     = var.prometheus_workspace_arns == null ? true : length(var.prometheus_workspace_arns) > 0
    error_message = "prometheus_workspace_arns must be null (every workspace) or a non-empty list."
  }

  validation {
    condition = var.prometheus_workspace_arns == null ? true : alltrue([
      for a in var.prometheus_workspace_arns : a == "*" || can(regex("^arn:aws[a-z-]*:aps:[^:]+:[^:]+:workspace/[^:]+$", a))
    ])
    error_message = "Every prometheus_workspace_arns entry must be \"*\" or a workspace ARN such as arn:aws:aps:us-east-1:111122223333:workspace/ws-0123abcd."
  }
}

variable "enable_cost_explorer" {
  type        = bool
  description = <<-EOT
    Grants `ce:GetCostAndUsage` (Resource `*`: the action supports no resource scoping), which lets
    SRE Agent's cloud budget read daily spend with a split by service and exclude credits.

    AWS charges 0.01 USD for each Cost Explorer API request, and SRE Agent makes at most 10 a day
    for an account. Without it the cloud budget reads the free CloudWatch billing metric
    (`AWS/Billing` in us-east-1, covered by the `cloudwatch:GetMetricStatistics` and
    `cloudwatch:ListMetrics` reads of `enable_observability`), which has no split by service and
    includes credits.

    Off by default. `enable_cost` already grants `ce:Get*`, which covers this action, so this input
    matters when you set `enable_cost` to false and still want the cloud budget's spend read.
  EOT
  default     = false
}

variable "enable_image_pull" {
  type        = bool
  description = <<-EOT
    Grants `ecr:GetAuthorizationToken`, `ecr:BatchGetImage` and `ecr:GetDownloadUrlForLayer` on
    `*`, which lets SRE Agent pull your ECR images, layers included, to list the packages inside
    them. **This reads image contents**, which is why it is off by default.

    SRE Agent assumes the role again for each pull, with a session policy that narrows it to that
    one repository for 900 seconds. The pulled layers leave your account, and a pull from another
    region or over the internet is billed to you as data transfer.

    Without it those images are listed as not covered for content reading, and are checked with
    ECR's own scan results only (`ecr:DescribeImageScanFindings`, which `enable_inventory` grants).
  EOT
  default     = false
}
