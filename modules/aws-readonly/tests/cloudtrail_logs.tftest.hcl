# The CloudTrail log bucket inputs: the one place this role reads object contents. Nothing set renders
# the policy exactly as before; each input set adds exactly what SRE Agent's AWS integration guide names.

provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
}

override_resource {
  target = aws_iam_role.this
  values = {
    name = "sre-agent-readonly"
    arn  = "arn:aws:iam::111122223333:role/sre-agent-readonly"
  }
}

override_resource {
  target = aws_iam_policy.this
  values = {
    arn = "arn:aws:iam::111122223333:policy/sre-agent-readonly"
  }
}

override_resource {
  target = aws_iam_role_policy_attachment.this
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
}

# The fixture is the document a plan with no optional input renders; it changes only when a default
# grant does.
run "nothing_set_renders_the_policy_byte_for_byte" {
  command = apply

  assert {
    condition     = data.aws_iam_policy_document.readonly.json == trimspace(file("tests/fixtures/default-policy.json"))
    error_message = "the policy of a plan that sets no CloudTrail log input changed"
  }

  assert {
    condition     = length(data.aws_caller_identity.current) == 0 && !contains(output.enabled_services, "cloudtrail_log_files")
    error_message = "with no bucket the module must not ask who the caller is, nor report log files"
  }
}

run "a_bucket_adds_the_list_and_read_statements_for_this_account_only" {
  command = apply

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
  }

  assert {
    condition = jsonencode([
      for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement : s if s.Sid == "CloudTrailLogList"
      ]) == jsonencode([{
        Action    = "s3:ListBucket"
        Condition = { StringLike = { "s3:prefix" = "AWSLogs/111122223333/CloudTrail/*" } }
        Effect    = "Allow"
        Resource  = "arn:aws:s3:::example-trail-logs"
        Sid       = "CloudTrailLogList"
    }])
    error_message = "CloudTrailLogList must be s3:ListBucket on the bucket, limited to this account's CloudTrail folder"
  }

  assert {
    condition = jsonencode([
      for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement : s if s.Sid == "CloudTrailLogRead"
      ]) == jsonencode([{
        Action   = "s3:GetObject"
        Effect   = "Allow"
        Resource = "arn:aws:s3:::example-trail-logs/AWSLogs/111122223333/CloudTrail/*"
        Sid      = "CloudTrailLogRead"
    }])
    error_message = "CloudTrailLogRead must be s3:GetObject on this account's CloudTrail objects only"
  }

  # Those two and nothing else are new: the rest is the policy as it was.
  assert {
    condition = jsonencode([
      for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement :
      s if !contains(["CloudTrailLogList", "CloudTrailLogRead"], s.Sid)
    ]) == jsonencode(jsondecode(file("tests/fixtures/default-policy.json")).Statement)
    error_message = "a bucket must add CloudTrailLogList and CloudTrailLogRead and change nothing else"
  }

  assert {
    condition     = contains(output.enabled_services, "cloudtrail_log_files")
    error_message = "enabled_services must say that log files are readable"
  }
}

run "a_prefix_comes_before_awslogs" {
  command = apply

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_prefix     = "audit/trail"
  }

  assert {
    condition = jsonencode([
      for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement :
      try(s.Condition.StringLike["s3:prefix"], s.Resource) if startswith(s.Sid, "CloudTrailLog")
    ]) == jsonencode(["audit/trail/AWSLogs/111122223333/CloudTrail/*", "arn:aws:s3:::example-trail-logs/audit/trail/AWSLogs/111122223333/CloudTrail/*"])
    error_message = "the prefix must precede AWSLogs in both statements"
  }
}

run "an_organization_trail_has_the_organization_id_before_the_account" {
  command = apply

  variables {
    cloudtrail_log_bucket_arn  = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_prefix      = "audit"
    cloudtrail_organization_id = "o-a1b2c3d4e5"
  }

  assert {
    condition = jsonencode([
      for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement :
      try(s.Condition.StringLike["s3:prefix"], s.Resource) if startswith(s.Sid, "CloudTrailLog")
    ]) == jsonencode(["audit/AWSLogs/o-a1b2c3d4e5/111122223333/CloudTrail/*", "arn:aws:s3:::example-trail-logs/audit/AWSLogs/o-a1b2c3d4e5/111122223333/CloudTrail/*"])
    error_message = "an organization trail's folder is AWSLogs/<organization id>/<account>/CloudTrail"
  }
}

run "kms_keys_add_decrypt_on_those_keys_only" {
  command = apply

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_kms_key_arns = [
      "arn:aws:kms:us-east-1:777788889999:key/1234abcd-12ab-34cd-56ef-1234567890ab",
      "arn:aws:kms:eu-west-1:777788889999:key/mrk-1234abcd12ab34cd56ef1234567890ab",
    ]
  }

  assert {
    condition = jsonencode([
      for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement :
      [s.Effect, flatten([s.Action]), sort(flatten([s.Resource]))] if s.Sid == "CloudTrailLogDecrypt"
      ]) == jsonencode([["Allow", ["kms:Decrypt"], [
        "arn:aws:kms:eu-west-1:777788889999:key/mrk-1234abcd12ab34cd56ef1234567890ab",
        "arn:aws:kms:us-east-1:777788889999:key/1234abcd-12ab-34cd-56ef-1234567890ab",
    ]]])
    error_message = "CloudTrailLogDecrypt must be kms:Decrypt on the listed keys"
  }
}

run "the_grant_does_not_depend_on_the_storage_group" {
  command = apply

  variables {
    enable_storage            = false
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
  }

  assert {
    condition = jsonencode([
      for s in jsondecode(data.aws_iam_policy_document.readonly.json).Statement :
      s.Sid if length([for a in flatten([s.Action]) : a if startswith(a, "s3:")]) > 0
    ]) == jsonencode(["CloudTrailLogList", "CloudTrailLogRead"])
    error_message = "with the storage group off, the trail's two statements are the only s3 grants"
  }
}

# The largest document these inputs can make beside the default groups still fits a managed policy.
run "the_longest_accepted_inputs_fit_one_policy" {
  command = apply

  variables {
    enable_image_pull           = true
    enable_cost_explorer        = true
    cloudtrail_log_bucket_arn   = "arn:aws-us-gov:s3:::${join("", [for i in range(63) : "b"])}"
    cloudtrail_log_prefix       = join("", [for i in range(200) : "p"])
    cloudtrail_organization_id  = "o-${join("", [for i in range(32) : "a"])}"
    cloudtrail_log_kms_key_arns = [for i in range(10) : "arn:aws-us-gov:kms:us-gov-west-1:777788889999:key/1234abcd-12ab-34cd-56ef-12345678900${i}"]
  }

  assert {
    condition     = length(data.aws_iam_policy_document.readonly.minified_json) <= 6144
    error_message = "the policy is above the 6,144 characters AWS allows"
  }
}

run "a_bucket_name_instead_of_an_arn_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn = "example-trail-logs"
  }

  expect_failures = [var.cloudtrail_log_bucket_arn]
}

run "a_wildcard_bucket_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::*"
  }

  expect_failures = [var.cloudtrail_log_bucket_arn]
}

run "a_bucket_arn_with_an_object_path_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs/AWSLogs"
  }

  expect_failures = [var.cloudtrail_log_bucket_arn]
}

run "a_prefix_with_a_leading_slash_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_prefix     = "/audit"
  }

  expect_failures = [var.cloudtrail_log_prefix]
}

run "a_prefix_with_a_trailing_slash_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_prefix     = "audit/"
  }

  expect_failures = [var.cloudtrail_log_prefix]
}

run "a_prefix_that_climbs_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_prefix     = "audit/../other"
  }

  expect_failures = [var.cloudtrail_log_prefix]
}

run "a_prefix_with_a_wildcard_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_prefix     = "*"
  }

  expect_failures = [var.cloudtrail_log_prefix]
}

run "an_organization_id_of_another_form_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn  = "arn:aws:s3:::example-trail-logs"
    cloudtrail_organization_id = "ou-a1b2c3d4e5"
  }

  expect_failures = [var.cloudtrail_organization_id]
}

run "a_key_alias_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn   = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_kms_key_arns = ["arn:aws:kms:us-east-1:111122223333:alias/trail"]
  }

  expect_failures = [var.cloudtrail_log_kms_key_arns]
}

run "a_wildcard_key_is_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn   = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_kms_key_arns = ["arn:aws:kms:us-east-1:111122223333:key/*"]
  }

  expect_failures = [var.cloudtrail_log_kms_key_arns]
}

run "eleven_keys_are_refused" {
  command = plan

  variables {
    cloudtrail_log_bucket_arn   = "arn:aws:s3:::example-trail-logs"
    cloudtrail_log_kms_key_arns = [for i in range(11) : "arn:aws:kms:us-east-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890${i + 10}"]
  }

  expect_failures = [var.cloudtrail_log_kms_key_arns]
}

run "a_prefix_without_a_bucket_is_refused" {
  command = plan

  variables {
    cloudtrail_log_prefix = "audit"
  }

  expect_failures = [aws_iam_policy.this]
}

run "an_organization_id_without_a_bucket_is_refused" {
  command = plan

  variables {
    cloudtrail_organization_id = "o-a1b2c3d4e5"
  }

  expect_failures = [aws_iam_policy.this]
}

run "a_key_without_a_bucket_is_refused" {
  command = plan

  variables {
    cloudtrail_log_kms_key_arns = ["arn:aws:kms:us-east-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
  }

  expect_failures = [aws_iam_policy.this]
}

run "an_account_that_is_not_twelve_digits_is_refused" {
  command = plan

  override_data {
    target = data.aws_caller_identity.current
    values = {
      account_id = "not-an-account"
    }
  }

  variables {
    cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
  }

  expect_failures = [data.aws_caller_identity.current]
}
