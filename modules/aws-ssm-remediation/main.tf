/**
 * Opt-in remediation access for SRE Agent.
 *
 * This grants `ssm:SendCommand`, which is arbitrary command execution on the
 * instances it covers. Read the README before applying it.
 */

locals {
  # Scoping by tag is the difference between "SRE Agent can run commands on the
  # instances you nominated" and "on everything in the account". The default
  # requires an opt-in tag rather than allowing "*", so forgetting to scope
  # fails closed.
  instance_conditions = [
    for key, values in var.target_instance_tags : {
      test     = "StringEquals"
      variable = "ssm:resourceTag/${key}"
      values   = values
    }
  ]

  document_arns = [
    for name in var.allowed_documents :
    "arn:${var.aws_partition}:ssm:${var.aws_region}::document/${name}"
  ]

  # The policy's size as AWS counts it (JSON without whitespace), from the two lists that grow it
  # plus 800 for everything else at its longest. Worked out here because the rendered document
  # names the role's ARN, which is unknown before the role exists.
  policy_size = 800 + length(jsonencode(local.document_arns)) + length(jsonencode({
    for key, values in var.target_instance_tags : "ssm:resourceTag/${key}" => values
  }))
}

data "aws_caller_identity" "current" {}

# A tagless grant would cover every managed instance in the account. Refuse at
# plan time rather than discovering it in an audit.
resource "terraform_data" "requires_scoping" {
  lifecycle {
    precondition {
      condition     = length(var.target_instance_tags) > 0 || var.i_understand_this_covers_every_instance
      error_message = <<-EOT
        target_instance_tags is empty, which would let SRE Agent run commands on
        EVERY SSM-managed instance in this account.

        Either scope it (recommended):
            target_instance_tags = { "sre-agent-remediation" = ["true"] }

        or, if that is genuinely what you want, set
        i_understand_this_covers_every_instance = true.
      EOT
    }

    precondition {
      condition     = local.policy_size <= 6144
      error_message = "The policy would be about ${local.policy_size} characters and AWS allows 6,144. Shorten allowed_documents or target_instance_tags: list fewer documents, or fewer tag keys and values."
    }
  }
}

data "aws_iam_policy_document" "remediation" {
  # The command itself, narrowed on two axes: which instances, and which
  # documents. AWS-RunShellScript is arbitrary shell, so an operator who wants
  # a genuinely bounded grant should replace it with their own document.
  statement {
    sid       = "SendCommandToInstances"
    effect    = "Allow"
    actions   = ["ssm:SendCommand"]
    resources = ["arn:${var.aws_partition}:ec2:${var.aws_region}:${data.aws_caller_identity.current.account_id}:instance/*"]

    dynamic "condition" {
      for_each = local.instance_conditions

      content {
        test     = condition.value.test
        variable = condition.value.variable
        values   = condition.value.values
      }
    }
  }

  statement {
    sid       = "SendCommandWithDocuments"
    effect    = "Allow"
    actions   = ["ssm:SendCommand"]
    resources = local.document_arns
  }

  # Reading back what a command did. Without these the product can start work
  # it cannot report the result of, which is worse than not starting it.
  statement {
    sid    = "ReadCommandResults"
    effect = "Allow"
    actions = [
      "ssm:GetCommandInvocation",
      "ssm:ListCommandInvocations",
      "ssm:ListCommands",
    ]
    resources = ["*"]
  }

  # So the product can tell "the instance is offline" from "the command failed",
  # which are different incidents.
  statement {
    sid       = "DescribeManagedInstances"
    effect    = "Allow"
    actions   = ["ssm:DescribeInstanceInformation"]
    resources = ["*"]
  }

  # The one statement here that names this role itself: it can simulate only
  # the role it rides on, so the product's Verify button can check this role
  # against what the app derived without a single write. Refuse it and only
  # the verification stops working.
  dynamic "statement" {
    for_each = var.enable_verification ? [1] : []

    content {
      sid       = "Verification"
      effect    = "Allow"
      actions   = ["iam:SimulatePrincipalPolicy"]
      resources = [aws_iam_role.this.arn]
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

    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.external_id]
    }
  }
}

# A separate role from the read-only one on purpose. Revoking remediation should
# not mean losing observability, and the two want different review cadences.
resource "aws_iam_role" "this" {
  name                 = var.role_name
  description          = "Remediation (ssm:SendCommand), assumed by the SRE Agent platform"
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
  description = "Command execution SRE Agent may perform in this account"
  policy      = data.aws_iam_policy_document.remediation.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "this" {
  role       = aws_iam_role.this.name
  policy_arn = aws_iam_policy.this.arn
}
