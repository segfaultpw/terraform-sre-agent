/**
 * Read-only AWS access for SRE Agent.
 *
 * Broad by design: better FinOps estimates, better capacity planning, and
 * better correlation during an investigation all come from seeing more of the
 * account, not less. You cannot tell whether a volume is waste without knowing
 * what it is attached to, and you cannot tie an incident to a change without
 * seeing both.
 *
 * ## The line this policy draws
 *
 * **Control plane, not data plane.** SRE Agent reads the *shape* of your
 * infrastructure: what exists, how it is configured, what it costs, what
 * changed. Never the data inside it.
 *
 * So this grants `s3:ListBucket` and `s3:GetBucketTagging` but not
 * `s3:GetObject`; `dynamodb:DescribeTable` but not `GetItem`, `Query` or
 * `Scan`; `kinesis:DescribeStream` but not `GetRecords`;
 * `secretsmanager:DescribeSecret` but not `GetSecretValue`;
 * `ssm:DescribeParameters` but not `GetParameter`.
 *
 * There are two exceptions, both opt-in and off by default. With
 * `cloudtrail_log_bucket_arn` set, the role can read the objects under this
 * account's CloudTrail folder in that bucket (`s3:GetObject`), and nothing else in
 * it. With `enable_image_pull` set, it can pull the images in your ECR
 * repositories, layers included, so SRE Agent can read what is inside them.
 *
 * That is deliberately a different line from AWS's own `ReadOnlyAccess` managed
 * policy, which *does* include `s3:Get*` and `dynamodb:GetItem` and would let
 * this role read your customers' data. If you were about to reach for
 * `ReadOnlyAccess` because it is easier, that is the reason not to.
 *
 * Everything here is read-only: nothing can create, modify or delete.
 */

locals {
  observability_actions = [
    "cloudwatch:Describe*",
    "cloudwatch:Get*",
    "cloudwatch:List*",
    "logs:Describe*",
    "logs:Get*",
    "logs:List*",
    "logs:FilterLogEvents",
    "logs:StartQuery",
    "logs:StopQuery",
    "xray:Get*",
    "xray:BatchGet*",
    "cloudtrail:LookupEvents",
    "cloudtrail:Describe*",
    "cloudtrail:Get*",
    "health:Describe*",
    "applicationinsights:Describe*",
    "applicationinsights:List*",
  ]

  # Each log group ARN stands for the group itself and for its streams: the Logs
  # actions that read events name the group (FilterLogEvents, StartQuery) or a
  # stream of it (GetLogEvents), so both forms are granted. The name part cannot
  # hold a colon, which is what lets the regex cut a trailing ":*" off cleanly.
  log_group_bases     = var.log_group_arns == null ? [] : [for a in var.log_group_arns : regex("^arn:aws[a-z-]*:logs:[^:]+:[^:]+:log-group:[^:]+", a)]
  log_group_resources = distinct(flatten([for b in local.log_group_bases : [b, "${b}:*"]]))
  scope_logs          = var.enable_observability && length(local.log_group_resources) > 0

  # CloudTrail delivers to [prefix/]AWSLogs/[organization id/]account/CloudTrail/.
  trail_logs = var.cloudtrail_log_bucket_arn != null
  trail_folder = local.trail_logs ? join("/", compact([
    var.cloudtrail_log_prefix,
    "AWSLogs",
    var.cloudtrail_organization_id,
    one(data.aws_caller_identity.current[*].account_id),
    "CloudTrail",
  ])) : null

  prometheus_resources = var.prometheus_workspace_arns == null ? ["*"] : var.prometheus_workspace_arns

  # Grouped rather than one toggle per service: at this breadth a per-service
  # list is unreviewable, and the groups match how people actually reason about
  # what they are willing to expose.
  statements = {
    # --- Compute -----------------------------------------------------------
    # Instances, EBS volumes, EIPs, snapshots, AMIs, security groups, subnets
    # and VPCs all arrive via ec2:Describe*. Capacity planning and most FinOps
    # waste detectors are built on this group.
    compute = {
      enabled = var.enable_compute
      actions = [
        "ec2:Describe*",
        # Get*, not Describe*: the account's EBS encryption-by-default bit,
        # read by the compliance posture scan for encryption evidence.
        "ec2:GetEbsEncryptionByDefault",
        "autoscaling:Describe*",
        # The autoscaling targets of ECS services, a separate IAM namespace: config drift
        # reads them to know which desired counts an autoscaler owns.
        "application-autoscaling:DescribeScalableTargets",
        "ecs:List*",
        "ecs:Describe*",
        "eks:List*",
        "eks:Describe*",
        "lambda:List*",
        "lambda:Get*",
        "elasticbeanstalk:Describe*",
        "elasticbeanstalk:List*",
        "batch:Describe*",
        "batch:List*",
      ]
    }

    # --- Storage -----------------------------------------------------------
    # Bucket and filesystem *configuration*: class, lifecycle, tags, versioning.
    # This is what turns "you have 400 buckets" into "this one has no lifecycle
    # rule and is costing you".
    #
    # Excludes s3:GetObject. Listing a bucket's keys is included because
    # inventory needs it; reading their contents is not.
    storage = {
      enabled = var.enable_storage
      actions = [
        "s3:ListAllMyBuckets",
        "s3:ListBucket",
        "s3:GetBucketLocation",
        "s3:GetBucketTagging",
        "s3:GetBucketVersioning",
        "s3:GetBucketPublicAccessBlock",
        "s3:GetLifecycleConfiguration",
        "s3:GetEncryptionConfiguration",
        "s3:GetIntelligentTieringConfiguration",
        "s3:GetStorageLensConfiguration",
        "elasticfilesystem:Describe*",
        "fsx:Describe*",
        "fsx:List*",
        "backup:Describe*",
        "backup:List*",
      ]
    }

    # --- Databases ---------------------------------------------------------
    # Metadata, configuration and sizing. DescribeTable tells you a table's
    # capacity mode; GetItem would tell you what is in it, so it is absent.
    databases = {
      enabled = var.enable_databases
      actions = [
        "rds:Describe*",
        "rds:List*",
        "dynamodb:DescribeTable",
        "dynamodb:DescribeTimeToLive",
        "dynamodb:DescribeContinuousBackups",
        "dynamodb:DescribeGlobalTable",
        "dynamodb:DescribeLimits",
        "dynamodb:ListTables",
        "dynamodb:ListTagsOfResource",
        "dynamodb:ListGlobalTables",
        "dynamodb:ListBackups",
        "elasticache:Describe*",
        "elasticache:List*",
        "redshift:Describe*",
        "memorydb:Describe*",
      ]
    }

    # --- Streaming and messaging -------------------------------------------
    # Stream and queue shape, not payloads: DescribeStream but not GetRecords,
    # GetQueueAttributes but not ReceiveMessage.
    streaming = {
      enabled = var.enable_streaming
      actions = [
        "kinesis:DescribeStream",
        "kinesis:DescribeStreamSummary",
        "kinesis:DescribeLimits",
        "kinesis:ListStreams",
        "kinesis:ListShards",
        "kinesis:ListTagsForStream",
        "firehose:DescribeDeliveryStream",
        "firehose:ListDeliveryStreams",
        "firehose:ListTagsForDeliveryStream",
        "sqs:GetQueueAttributes",
        "sqs:ListQueues",
        "sqs:ListQueueTags",
        "sns:GetTopicAttributes",
        "sns:GetSubscriptionAttributes",
        "sns:List*",
        "kafka:Describe*",
        "kafka:List*",
        "events:Describe*",
        "events:List*",
      ]
    }

    # --- Networking --------------------------------------------------------
    # How traffic reaches a workload, and where "the service is down" is usually
    # first visible. VPC, subnet and security-group detail arrives via
    # ec2:Describe* in the compute group.
    #
    # ACM sits here because a certificate is TLS termination for the load
    # balancers and CloudFront distributions in this same group, and an
    # expiring one takes them all down together. Describe and List only:
    # acm:GetCertificate and acm:ExportCertificate are deliberately absent,
    # because Export hands back the private key of an exportable certificate,
    # which is data rather than shape.
    networking = {
      enabled = var.enable_networking
      actions = [
        "acm:DescribeCertificate",
        "acm:ListCertificates",
        "acm:ListTagsForCertificate",
        "elasticloadbalancing:Describe*",
        "route53:Get*",
        "route53:List*",
        "route53resolver:Get*",
        "route53resolver:List*",
        "cloudfront:Get*",
        "cloudfront:List*",
        "directconnect:Describe*",
        "globalaccelerator:Describe*",
        "globalaccelerator:List*",
      ]
    }

    # --- Observability -----------------------------------------------------
    # Metrics, logs, traces, and the change history an investigation correlates
    # against. logs:StopQuery is write-shaped: it takes no resource, so it can
    # cancel any running query in the account, not only one this role started.
    #
    # With log_group_arns set, every logs: action leaves this statement (the list
    # lives in local.observability_actions) and comes back in the separate Logs
    # policy at the end of this file, scoped to those log groups.
    observability = {
      enabled = var.enable_observability
      actions = local.scope_logs ? [for a in local.observability_actions : a if !startswith(a, "logs:")] : local.observability_actions
    }

    # --- Cost --------------------------------------------------------------
    # What things actually cost, rather than what a price list says they cost.
    # Compute Optimizer is AWS's own rightsizing analysis, which is stronger
    # evidence than inferring from CPU alone.
    #
    # Note that ce: and pricing: calls are themselves billed per request.
    cost = {
      enabled = var.enable_cost
      actions = [
        "ce:Get*",
        "ce:Describe*",
        "ce:List*",
        "budgets:Describe*",
        "budgets:View*",
        "cur:Describe*",
        "pricing:Get*",
        "pricing:Describe*",
        "savingsplans:Describe*",
        "savingsplans:List*",
        "compute-optimizer:Get*",
        "compute-optimizer:Describe*",
        "cost-optimization-hub:Get*",
        "cost-optimization-hub:List*",
      ]
    }

    # --- Ownership and governance ------------------------------------------
    # The tagging API resolves ownership across every service at once, instead
    # of asking each one separately and missing whatever neither side knows.
    governance = {
      enabled = var.enable_governance
      actions = [
        "tag:GetResources",
        "tag:GetTagKeys",
        "tag:GetTagValues",
        "resource-groups:Get*",
        "resource-groups:List*",
        "config:Describe*",
        "config:Get*",
        "config:List*",
        "organizations:Describe*",
        "organizations:List*",
        "servicequotas:Get*",
        "servicequotas:List*",
        "sts:GetCallerIdentity",
      ]
    }

    # --- Identity ----------------------------------------------------------
    # Turns a CloudTrail entry from "some principal" into "this role", which is
    # the difference between a timeline and an explanation.
    #
    # Exposes your principal inventory (names, policies, last-used), though no
    # credentials. Separate toggle for anyone who would rather it did not.
    #
    # GenerateCredentialReport and the sso/identitystore reads joined in v2.3
    # for the compliance posture scan: the credential report carries key ages
    # and MFA facts (never secrets), and Identity Center is how "who can reach
    # this account" gets answered when people arrive through SSO rather than
    # as IAM users. The Generate* verbs here only compute reports.
    identity = {
      enabled = var.enable_identity_read
      actions = [
        "iam:Get*",
        "iam:List*",
        "iam:GenerateServiceLastAccessedDetails",
        "iam:GenerateCredentialReport",
        "sso:Describe*",
        "sso:List*",
        "identitystore:Describe*",
        "identitystore:List*",
      ]
    }

    # --- Inventory ---------------------------------------------------------
    # Existence and configuration of things the groups above do not name, so a
    # service nobody thought of still shows up.
    inventory = {
      enabled = var.enable_inventory
      actions = [
        "ssm:DescribeInstanceInformation",
        "ssm:DescribeParameters",
        "ssm:ListTagsForResource",
        "ssm:GetInventory",
        "ssm:GetInventorySchema",
        "secretsmanager:ListSecrets",
        "secretsmanager:DescribeSecret",
        "ecr:Describe*",
        "ecr:List*",
        "ecr:GetLifecyclePolicy",
        "states:Describe*",
        "states:List*",
      ]
    }

    # --- Bedrock (not read-only) -------------------------------------------
    # Only if you point SRE Agent's AI provider at Bedrock in your own account.
    # Off by default: InvokeModel bills you directly, and most deployments use
    # the platform's configured provider.
    bedrock = {
      enabled = var.enable_bedrock
      actions = [
        "bedrock:ListFoundationModels",
        "bedrock:InvokeModel",
        "bedrock:InvokeModelWithResponseStream",
      ]
    }

    # --- Amazon Managed Prometheus -----------------------------------------
    # Reads metrics from an AMP workspace: instant and range queries, label
    # names and values, series and metric metadata. No write action exists in
    # this group: nothing here can remote-write, delete a workspace or change
    # its rules or alerts. Off by default because most accounts have no workspace. The
    # one group that can be scoped to chosen resources through its own
    # variable, prometheus_workspace_arns.
    prometheus = {
      enabled   = var.enable_prometheus
      resources = local.prometheus_resources
      actions = [
        "aps:QueryMetrics",
        "aps:GetLabels",
        "aps:GetSeries",
        "aps:GetMetricMetadata",
        # GET /api/v1/rules, which SRE Agent's alert follow-up reads to learn what an
        # alerting rule is doing now. AMP has no action for /api/v1/status/config.
        "aps:ListRules",
      ]
    }
  }

  enabled_statements = { for name, s in local.statements : name => s if s.enabled }

  has_optional = local.trail_logs || var.enable_image_pull

  # The size of the main policy as AWS counts it (JSON without whitespace), worked out from the
  # inputs alone. The rendered document names the role's ARN, which is unknown before the role
  # exists, so measuring it could not refuse a first plan. Never below the rendered size.
  main_policy_size = length(jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        for name, s in local.enabled_statements : {
          Sid      = title(name)
          Effect   = "Allow"
          Action   = s.actions
          Resource = try(s.resources, ["*"])
        }
      ],
      var.enable_verification ? [{
        Sid      = "Verification"
        Effect   = "Allow"
        Action   = "iam:SimulatePrincipalPolicy"
        Resource = "arn:aws-us-gov:iam::000000000000:role/${var.role_name}"
      }] : [],
      var.enable_cost_explorer ? [{
        Sid      = "CostExplorerRead"
        Effect   = "Allow"
        Action   = "ce:GetCostAndUsage"
        Resource = "*"
      }] : [],
    )
  }))
}

# Fail during plan rather than handing over a role that grants nothing. An
# operator who disabled every group has almost certainly misread the variables,
# and a role with an empty policy fails later as opaque AccessDenied errors
# inside the product.
resource "terraform_data" "at_least_one_service" {
  lifecycle {
    precondition {
      condition     = length(local.enabled_statements) > 0
      error_message = "At least one service group must be enabled, otherwise this role grants nothing."
    }
  }
}

# The account whose CloudTrail folder is granted is the role's own, which is the account SRE Agent
# reads with it. Asked only when a bucket is set, so a plan without one is unchanged.
data "aws_caller_identity" "current" {
  count = var.cloudtrail_log_bucket_arn == null ? 0 : 1

  lifecycle {
    postcondition {
      condition     = can(regex("^[0-9]{12}$", self.account_id))
      error_message = "The AWS provider did not answer a 12 digit account id, so the CloudTrail folder to grant is unknown."
    }
  }
}

# The two switches below were removed from the product's needs in 4.0 and stay only so an
# existing module call keeps planning. A check warns without failing the plan.
check "deprecated_enable_waf_read" {
  assert {
    condition     = !var.enable_waf_read
    error_message = "enable_waf_read is deprecated and has no effect: SRE Agent no longer reads WAF, and nothing is granted for it. Remove the argument; it will be removed in 5.0."
  }
}

check "deprecated_enable_apigateway_read" {
  assert {
    condition     = !var.enable_apigateway_read
    error_message = "enable_apigateway_read is deprecated and has no effect: SRE Agent no longer reads API Gateway, and nothing is granted for it. Remove the argument; it will be removed in 5.0."
  }
}

data "aws_iam_policy_document" "readonly" {
  # Named iterator purely for readability: the default would also be called
  # `statement`, which reads as if the block were referring to itself.
  dynamic "statement" {
    for_each = local.enabled_statements
    iterator = group

    content {
      sid       = title(group.key)
      effect    = "Allow"
      actions   = group.value.actions
      resources = try(group.value.resources, ["*"])
    }
  }

  # Outside the group map because it is the one statement here that is NOT
  # resource "*": it can simulate only the role it rides on, so the product's
  # Verify button can check this role against what the app derived without a
  # single write. Its own toggle for the same reason the groups have theirs;
  # refuse it and only the verification stops working.
  dynamic "statement" {
    for_each = var.enable_verification ? [1] : []

    content {
      sid       = "Verification"
      effect    = "Allow"
      actions   = ["iam:SimulatePrincipalPolicy"]
      resources = [aws_iam_role.this.arn]
    }
  }

  # One action, on "*": ce:GetCostAndUsage supports no resource-level scoping. SRE Agent's cloud
  # budget reads daily spend with it (split by service, credits excluded). Cost Explorer bills
  # 0.01 USD per request. Off by default, so a plan that leaves it unset renders the policy it
  # always did. The enable_cost group already holds ce:Get*, which covers this action, so the
  # statement matters when enable_cost is false.
  dynamic "statement" {
    for_each = var.enable_cost_explorer ? [1] : []

    content {
      sid       = "CostExplorerRead"
      effect    = "Allow"
      actions   = ["ce:GetCostAndUsage"]
      resources = ["*"]
    }
  }
}

# The two bulky opt-in grants that are not service groups live in their own policy: with them in the
# main one, the longest accepted inputs rendered more than the 6,144 characters AWS allows.
data "aws_iam_policy_document" "optional" {
  count = local.has_optional ? 1 : 0

  # Pulling an image reads its contents, so it has its own switch, off by default, and does not
  # ride on enable_inventory. On "*" as SRE Agent's own policy asks for it: GetAuthorizationToken
  # takes no resource, and for each pull the product assumes this role again with a session policy
  # that narrows the other two to the one repository.
  dynamic "statement" {
    for_each = var.enable_image_pull ? [1] : []

    content {
      sid    = "ImagePull"
      effect = "Allow"
      actions = [
        "ecr:GetAuthorizationToken",
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer",
      ]
      resources = ["*"]
    }
  }

  # CloudTrail's delivered log files, only when a bucket is named. The listing is limited to this
  # account's CloudTrail folder and the objects are named down to it. enable_storage already allows
  # s3:ListBucket on every bucket, so the condition narrows the role only when that group is off;
  # s3:GetObject is granted here and nowhere else.
  dynamic "statement" {
    for_each = local.trail_logs ? [1] : []

    content {
      sid       = "CloudTrailLogList"
      effect    = "Allow"
      actions   = ["s3:ListBucket"]
      resources = [var.cloudtrail_log_bucket_arn]

      condition {
        test     = "StringLike"
        variable = "s3:prefix"
        values   = ["${local.trail_folder}/*"]
      }
    }
  }

  dynamic "statement" {
    for_each = local.trail_logs ? [1] : []

    content {
      sid       = "CloudTrailLogRead"
      effect    = "Allow"
      actions   = ["s3:GetObject"]
      resources = ["${var.cloudtrail_log_bucket_arn}/${local.trail_folder}/*"]
    }
  }

  dynamic "statement" {
    for_each = local.trail_logs && length(var.cloudtrail_log_kms_key_arns) > 0 ? [1] : []

    content {
      sid       = "CloudTrailLogDecrypt"
      effect    = "Allow"
      actions   = ["kms:Decrypt"]
      resources = var.cloudtrail_log_kms_key_arns
    }
  }
}

data "aws_iam_policy_document" "trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "AWS"
      identifiers = [var.trusted_principal_arn]
    }

    # The ExternalId is what stops the confused deputy: without it, anyone who
    # learns your role ARN and can get the platform to call AssumeRole on their
    # behalf reaches your account. SRE Agent generates one per organization;
    # copy it from the data-source settings page, never invent your own.
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.external_id]
    }
  }
}

resource "aws_iam_role" "this" {
  name                 = var.role_name
  description          = "Read-only access, assumed by the SRE Agent platform"
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = var.max_session_duration
  permissions_boundary = var.permissions_boundary_arn

  tags = var.tags

  lifecycle {
    precondition {
      condition     = length(jsonencode(jsondecode(data.aws_iam_policy_document.trust.json))) <= 2048
      error_message = "The trust policy is longer than the 2,048 characters AWS allows: external_id or trusted_principal_arn is too long. Copy both from the SRE Agent settings page."
    }
  }
}

resource "aws_iam_policy" "this" {
  name        = var.policy_name
  description = "Read access SRE Agent uses to inspect this account (control plane only)"
  policy      = data.aws_iam_policy_document.readonly.json

  tags = var.tags

  # A trail setting without a bucket grants nothing, so it is a mistake to report rather than ignore.
  # A precondition here, because a variable validation cannot read another variable before 1.9.
  lifecycle {
    precondition {
      condition = var.cloudtrail_log_bucket_arn != null || (
        var.cloudtrail_log_prefix == "" && var.cloudtrail_organization_id == null && length(var.cloudtrail_log_kms_key_arns) == 0
      )
      error_message = "cloudtrail_log_prefix, cloudtrail_organization_id and cloudtrail_log_kms_key_arns need cloudtrail_log_bucket_arn."
    }

    precondition {
      condition     = local.main_policy_size <= 6144
      error_message = "The main policy would be ${local.main_policy_size} characters and AWS allows 6,144. prometheus_workspace_arns is the list that grows it: use IAM wildcards such as arn:aws:aps:us-east-1:111122223333:workspace/*, or leave it null for every workspace."
    }
  }

  # Order of an upgrade from 4.18.0 or older, which held the optional grants here: the new policy is
  # created and attached first, and only then does this one drop them, so the role never loses one.
  depends_on = [aws_iam_role_policy_attachment.optional]
}

resource "aws_iam_role_policy_attachment" "this" {
  role       = aws_iam_role.this.name
  policy_arn = aws_iam_policy.this.arn
}

# --- Image pull and CloudTrail log files ---------------------------------------
# Created and attached only when one of them is on. With log_group_arns this makes at most three
# policies from this module; a role takes 10 managed policies by default.
resource "aws_iam_policy" "optional" {
  count = local.has_optional ? 1 : 0

  name        = coalesce(var.optional_policy_name, "${var.policy_name}-optional")
  description = "Opt-in SRE Agent reads: ECR image pull and CloudTrail log files"
  policy      = data.aws_iam_policy_document.optional[0].json

  tags = var.tags

  lifecycle {
    precondition {
      condition     = length(jsonencode(jsondecode(data.aws_iam_policy_document.optional[0].json))) <= 6144
      error_message = "The optional policy is longer than the 6,144 characters AWS allows. cloudtrail_log_kms_key_arns is the list that grows it: check that every entry is a real key ARN, or list fewer keys."
    }
  }
}

resource "aws_iam_role_policy_attachment" "optional" {
  count = local.has_optional ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = aws_iam_policy.optional[0].arn
}

# --- CloudWatch Logs, scoped to log groups -----------------------------------
# A second managed policy, created and attached only when log_group_arns is set, so
# the main policy keeps its size (a managed policy holds at most 6,144 characters
# without whitespace, and a long list of groups would not fit beside the other
# groups) and a plan that leaves log_group_arns unset is byte for byte what it was.
#
# Two statements because IAM cannot scope every Logs action to a log group. The
# product calls seven: FilterLogEvents, StartQuery, GetQueryResults, GetLogEvents and
# GetLogGroupFields take a log group (or one of its streams) and are scoped here;
# DescribeLogGroups and StopQuery name no resource at all, so they stay on "*". The
# wildcards also give, on the listed groups only, the other group-scoped reads the
# group has always had (DescribeLogStreams, GetLogRecord and so on). Every Logs
# action that names no log group and is not one of those two (DescribeQueries,
# DescribeQueryDefinitions, DescribeResourcePolicies, DescribeExportTasks and about
# twenty more) is not granted at all while scoping is on.
data "aws_iam_policy_document" "logs_scoped" {
  count = local.scope_logs ? 1 : 0

  statement {
    sid    = "LogsScoped"
    effect = "Allow"
    actions = [
      "logs:Describe*",
      "logs:Get*",
      "logs:List*",
      "logs:FilterLogEvents",
      "logs:StartQuery",
    ]
    resources = local.log_group_resources
  }

  statement {
    sid    = "LogsAccountWide"
    effect = "Allow"
    actions = [
      "logs:DescribeLogGroups",
      "logs:StopQuery",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "logs_scoped" {
  count = local.scope_logs ? 1 : 0

  name        = var.logs_policy_name
  description = "CloudWatch Logs read access SRE Agent uses, limited to the log groups you listed"
  policy      = data.aws_iam_policy_document.logs_scoped[0].json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "logs_scoped" {
  count = local.scope_logs ? 1 : 0

  role       = aws_iam_role.this.name
  policy_arn = aws_iam_policy.logs_scoped[0].arn
}
