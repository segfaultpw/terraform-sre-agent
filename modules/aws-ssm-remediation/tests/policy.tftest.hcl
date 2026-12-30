# The ExternalId belongs in the trust policy's condition and nowhere a role listing would show it:
# a role description is readable by anyone who can call iam:GetRole or iam:ListRoles.

# A plan builds the policy documents locally, so no credentials are used or needed.
provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

# File-level, so no later run refreshes the resources an earlier one applied against AWS.
override_resource {
  target = aws_iam_role.this
  values = {
    arn = "arn:aws-us-gov:iam::123456789012:role/r234567890123456789012345678901234567890123456789012345678901234"
  }
}

override_resource {
  target = aws_iam_policy.this
  values = {
    arn = "arn:aws:iam::123456789012:policy/sre-agent"
  }
}

override_resource {
  target = aws_iam_role_policy_attachment.this
  values = {}
}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "123456789012"
  }
}

variables {
  external_id           = "0123456789abcdef0123"
  trusted_principal_arn = "arn:aws:iam::111122223333:role/sre-agent-platform"
  aws_region            = "us-east-1"
  enable_verification   = false
}

run "role_description_holds_no_external_id" {
  command = plan

  assert {
    condition     = !strcontains(aws_iam_role.this.description, var.external_id) && strcontains(aws_iam_role.this.description, "SRE Agent")
    error_message = "the role description names the ExternalId, or no longer says which product assumes the role"
  }

  assert {
    condition     = strcontains(data.aws_iam_policy_document.trust.json, var.external_id)
    error_message = "the trust policy lost its sts:ExternalId condition"
  }
}

# AWS refuses a managed policy above 6,144 characters without whitespace. The two lists are the only
# unbounded part of this one.
run "long_lists_that_fit_are_accepted_and_the_estimate_is_not_below_the_policy" {
  command = apply

  variables {
    aws_partition       = "aws-us-gov"
    aws_region          = "us-gov-west-1"
    enable_verification = true
    allowed_documents   = [for i in range(60) : "sre-agent-remediation-document-${i + 10}"]
  }

  assert {
    condition     = length(data.aws_iam_policy_document.remediation.minified_json) <= 6144 && local.policy_size >= length(data.aws_iam_policy_document.remediation.minified_json)
    error_message = "size ${length(data.aws_iam_policy_document.remediation.minified_json)}, estimate ${local.policy_size}"
  }
}

run "too_many_documents_are_refused_at_plan_time" {
  command = plan

  variables {
    allowed_documents = [for i in range(100) : "sre-agent-remediation-document-${i + 100}"]
  }

  expect_failures = [terraform_data.requires_scoping]
}

run "too_many_instance_tags_are_refused_at_plan_time" {
  command = plan

  variables {
    target_instance_tags = { for i in range(200) : "sre-agent-remediation-${i + 100}" => ["true"] }
  }

  expect_failures = [terraform_data.requires_scoping]
}

run "an_external_id_too_long_for_the_trust_policy_is_refused" {
  command = plan

  variables {
    external_id = join("", [for i in range(1023) : "xx"])
  }

  expect_failures = [aws_iam_role.this]
}
