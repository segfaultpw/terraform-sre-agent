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

# AWS refuses a managed policy above 6,144 characters without whitespace and a trust policy above
# 2,048. The longest names and tag key the variables accept still fit.
run "the_longest_inputs_fit_the_policy_limits" {
  command = apply

  variables {
    aws_partition       = "aws-us-gov"
    role_name           = "r234567890123456789012345678901234567890123456789012345678901234"
    protect_tag_key     = "t2345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678"
    enable_verification = false
  }

  assert {
    condition     = length(data.aws_iam_policy_document.hygiene.minified_json) <= 5000 && length(data.aws_iam_policy_document.trust.minified_json) <= 2048
    error_message = "a policy is above its limit"
  }
}

run "a_protect_tag_key_longer_than_aws_allows_is_refused" {
  command = plan

  variables {
    protect_tag_key = join("", [for i in range(129) : "t"])
  }

  expect_failures = [var.protect_tag_key]
}

run "an_external_id_too_long_for_the_trust_policy_is_refused" {
  command = plan

  variables {
    external_id = join("", [for i in range(1023) : "xx"])
  }

  expect_failures = [aws_iam_role.this]
}
