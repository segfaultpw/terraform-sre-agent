# AWS refuses a managed policy above 6,144 characters and a trust policy above 2,048, counted on the
# JSON without whitespace, which is what minified_json is. These runs render every document with the
# longest inputs the variables accept and pin where each grant lives.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

# A 64 character role name in the longest partition: the longest ARN the Verification statement can name.
override_resource {
  target = aws_iam_role.this
  values = {
    name = "sre-agent-readonly-012345678901234567890123456789012345678901234"
    arn  = "arn:aws-us-gov:iam::123456789012:role/sre-agent-readonly-012345678901234567890123456789012345678901234"
  }
}

override_resource {
  target = aws_iam_policy.this
  values = {
    arn = "arn:aws:iam::123456789012:policy/sre-agent-readonly"
  }
}

override_resource {
  target = aws_iam_role_policy_attachment.this
  values = {}
}

override_resource {
  target = aws_iam_policy.optional
  values = {
    arn = "arn:aws:iam::123456789012:policy/sre-agent-readonly-optional"
  }
}

override_resource {
  target = aws_iam_role_policy_attachment.optional
  values = {}
}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "111122223333"
  }
}

variables {
  external_id           = "0123456789abcdef0123"
  trusted_principal_arn = "arn:aws:iam::444455556666:role/sre-agent-platform"
  role_name             = "sre-agent-readonly-012345678901234567890123456789012345678901234"
}

run "every_policy_fits_with_every_grant_on_and_the_longest_inputs" {
  command = apply

  variables {
    enable_bedrock              = true
    enable_prometheus           = true
    enable_cost_explorer        = true
    enable_image_pull           = true
    cloudtrail_log_bucket_arn   = "arn:aws-us-gov:s3:::bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
    cloudtrail_log_prefix       = "ppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppp"
    cloudtrail_organization_id  = "o-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
    cloudtrail_log_kms_key_arns = [for i in range(10) : "arn:aws-us-gov:kms:us-gov-west-1:777788889999:key/1234abcd-12ab-34cd-56ef-12345678900${i}"]
  }

  assert {
    condition     = length(data.aws_iam_policy_document.readonly.minified_json) <= 5000
    error_message = "the main policy is above 5,000 characters: ${length(data.aws_iam_policy_document.readonly.minified_json)}"
  }

  assert {
    condition     = length(data.aws_iam_policy_document.optional[0].minified_json) <= 5000
    error_message = "the optional policy is above 5,000 characters: ${length(data.aws_iam_policy_document.optional[0].minified_json)}"
  }

  assert {
    condition     = length(data.aws_iam_policy_document.trust.minified_json) <= 2048
    error_message = "the trust policy is above 2,048 characters"
  }

  # The plan-time figure must never be below what is rendered, or AWS would be the one to refuse.
  assert {
    condition     = local.main_policy_size >= length(data.aws_iam_policy_document.readonly.minified_json) && local.main_policy_size - length(data.aws_iam_policy_document.readonly.minified_json) < 100
    error_message = "main_policy_size is ${local.main_policy_size}, the rendered policy ${length(data.aws_iam_policy_document.readonly.minified_json)}"
  }

  assert {
    condition     = length(aws_iam_policy.optional) == 1 && length(aws_iam_role_policy_attachment.optional) == 1
    error_message = "the optional policy must be created and attached"
  }

  assert {
    condition     = aws_iam_policy.optional[0].name == "sre-agent-readonly-optional" && output.optional_policy_arn == "arn:aws:iam::123456789012:policy/sre-agent-readonly-optional" && output.policy_arn == "arn:aws:iam::123456789012:policy/sre-agent-readonly"
    error_message = "the optional policy's name or an output is wrong"
  }
}

run "a_default_plan_has_one_policy" {
  command = apply

  assert {
    condition     = length(aws_iam_policy.optional) == 0 && length(aws_iam_role_policy_attachment.optional) == 0 && length(data.aws_iam_policy_document.optional) == 0 && length(aws_iam_policy.logs_scoped) == 0 && output.optional_policy_arn == null
    error_message = "a default plan must create the main policy only"
  }

  assert {
    condition     = length(data.aws_iam_policy_document.readonly.minified_json) <= 5000 && local.main_policy_size >= length(data.aws_iam_policy_document.readonly.minified_json)
    error_message = "the default policy is too long or main_policy_size is below it"
  }
}

run "image_pull_alone_puts_one_statement_in_the_optional_policy" {
  command = apply

  variables {
    enable_image_pull    = true
    optional_policy_name = "chosen-name"
  }

  assert {
    condition     = jsonencode([for s in jsondecode(data.aws_iam_policy_document.optional[0].json).Statement : s.Sid]) == jsonencode(["ImagePull"])
    error_message = "image pull alone must render ImagePull only"
  }

  assert {
    condition     = !contains([for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement : s.Sid], "ImagePull") && aws_iam_policy.optional[0].name == "chosen-name"
    error_message = "ImagePull must leave the main policy, and optional_policy_name must name the second"
  }
}

# The groups and switches that stay in the main policy need no second one.
run "bedrock_prometheus_and_cost_explorer_stay_in_the_main_policy" {
  command = apply

  variables {
    enable_bedrock       = true
    enable_prometheus    = true
    enable_cost_explorer = true
  }

  assert {
    condition = length(aws_iam_policy.optional) == 0 && alltrue([
      for sid in ["Bedrock", "Prometheus", "CostExplorerRead", "Verification"] :
      contains([for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement : s.Sid], sid)
    ])
    error_message = "Bedrock, Prometheus, CostExplorerRead and Verification belong to the main policy"
  }
}

# A list of workspace ARNs is the one customer list in the main policy.
run "a_long_list_of_workspaces_that_fits_is_accepted" {
  command = apply

  variables {
    enable_prometheus         = true
    prometheus_workspace_arns = [for i in range(20) : "arn:aws:aps:us-east-1:123456789012:workspace/ws-0123abcd-${i + 10}"]
  }

  assert {
    condition     = length(data.aws_iam_policy_document.readonly.minified_json) <= 6144
    error_message = "an accepted list rendered a policy above 6,144"
  }
}

run "too_many_workspaces_are_refused_at_plan_time" {
  command = plan

  variables {
    enable_prometheus         = true
    prometheus_workspace_arns = [for i in range(60) : "arn:aws:aps:us-east-1:123456789012:workspace/ws-0123abcd-${i + 10}"]
  }

  expect_failures = [aws_iam_policy.this]
}

run "key_arns_too_long_for_the_optional_policy_are_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn   = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_kms_key_arns = [for i in range(10) : "arn:aws:kms:us-east-1:111122223333:key/${join("", [for k in range(700) : "a"])}${i}"]
  }

  expect_failures = [aws_iam_policy.optional]
}

run "an_external_id_too_long_for_the_trust_policy_is_refused" {
  command = plan

  variables {
    external_id = join("", [for i in range(1023) : "xx"])
  }

  expect_failures = [aws_iam_role.this]
}
