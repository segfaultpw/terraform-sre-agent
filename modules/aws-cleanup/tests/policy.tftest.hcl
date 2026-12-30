# The policy this module writes must grant exactly what the product derives for the cleanup
# role (Settings, Infrastructure, Show the policy), for account 123456789012 in us-east-1 with
# every group on. The expected list below is that derivation, one line per
# "effect|action|resources|condition", so a drift in either side fails here.

# A plan builds the policy documents locally, so no credentials are used or needed.
provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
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

run "grants_what_the_product_derives" {
  command = plan

  assert {
    condition = toset(flatten([
      for s in jsondecode(data.aws_iam_policy_document.cleanup.json).Statement : [
        for a in flatten([s.Action]) :
        "${s.Effect}|${a}|${join(",", sort(flatten([s.Resource])))}|${try(jsonencode(s.Condition), "")}"
      ]
      ])) == toset([
      "Allow|autoscaling:DescribeLaunchConfigurations|*|",
      "Allow|cloudtrail:DescribeTrails|*|",
      "Allow|cloudtrail:LookupEvents|*|",
      "Allow|ec2:CreateSnapshot|arn:aws:ec2:us-east-1:123456789012:volume/*,arn:aws:ec2:us-east-1::snapshot/*|",
      "Allow|ec2:CreateTags|arn:aws:ec2:us-east-1:123456789012:volume/*,arn:aws:ec2:us-east-1::snapshot/*|{\"StringEquals\":{\"ec2:CreateAction\":[\"CreateSnapshot\",\"CreateVolume\"]}}",
      "Allow|ec2:CreateVolume|arn:aws:ec2:us-east-1:123456789012:volume/*,arn:aws:ec2:us-east-1::snapshot/*|",
      "Allow|ec2:DeleteSnapshot|arn:aws:ec2:us-east-1::snapshot/*|",
      "Allow|ec2:DeleteVolume|arn:aws:ec2:us-east-1:123456789012:volume/*|",
      "Allow|ec2:DeregisterImage|arn:aws:ec2:us-east-1::image/*|",
      "Allow|ec2:DescribeAddresses|*|",
      "Allow|ec2:DescribeAddressesAttribute|*|",
      "Allow|ec2:DescribeImageAttribute|*|",
      "Allow|ec2:DescribeImages|*|",
      "Allow|ec2:DescribeInstances|*|",
      "Allow|ec2:DescribeLaunchTemplateVersions|*|",
      "Allow|ec2:DescribeLaunchTemplates|*|",
      "Allow|ec2:DescribeSnapshotAttribute|*|",
      "Allow|ec2:DescribeSnapshots|*|",
      "Allow|ec2:DescribeVolumes|*|",
      "Allow|ec2:ListImagesInRecycleBin|*|",
      "Allow|ec2:ListSnapshotsInRecycleBin|*|",
      "Allow|ec2:ReleaseAddress|arn:aws:ec2:us-east-1:123456789012:elastic-ip/*|",
      "Allow|ec2:RestoreImageFromRecycleBin|arn:aws:ec2:us-east-1::image/*|",
      "Allow|ec2:RestoreSnapshotFromRecycleBin|arn:aws:ec2:us-east-1::snapshot/*|",
      "Allow|iam:DeleteAccessKey|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:DeleteLoginProfile|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:GetAccessKeyLastUsed|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:GetGroupPolicy|arn:aws:iam::123456789012:group/*|",
      "Allow|iam:GetLoginProfile|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:GetPolicy|arn:aws:iam::123456789012:policy/*|",
      "Allow|iam:GetPolicyVersion|arn:aws:iam::123456789012:policy/*|",
      "Allow|iam:GetUser|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:GetUserPolicy|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:ListAccessKeys|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:ListAttachedGroupPolicies|arn:aws:iam::123456789012:group/*|",
      "Allow|iam:ListAttachedUserPolicies|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:ListGroupPolicies|arn:aws:iam::123456789012:group/*|",
      "Allow|iam:ListGroupsForUser|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:ListMFADevices|arn:aws:iam::123456789012:user/*|",
      "Allow|iam:ListUserPolicies|arn:aws:iam::123456789012:user/*|",
      "Allow|kms:CreateGrant|arn:aws:kms:us-east-1:123456789012:key/*|{\"Bool\":{\"kms:GrantIsForAWSResource\":\"true\"},\"StringEquals\":{\"kms:ViaService\":\"ec2.us-east-1.amazonaws.com\"}}",
      "Allow|kms:Decrypt|arn:aws:kms:us-east-1:123456789012:key/*|{\"StringEquals\":{\"kms:ViaService\":\"ec2.us-east-1.amazonaws.com\"}}",
      "Allow|kms:DescribeKey|arn:aws:kms:us-east-1:123456789012:key/*|{\"StringEquals\":{\"kms:ViaService\":\"ec2.us-east-1.amazonaws.com\"}}",
      "Allow|kms:GenerateDataKeyWithoutPlaintext|arn:aws:kms:us-east-1:123456789012:key/*|{\"StringEquals\":{\"kms:ViaService\":\"ec2.us-east-1.amazonaws.com\"}}",
      "Allow|kms:ReEncryptFrom|arn:aws:kms:us-east-1:123456789012:key/*|{\"StringEquals\":{\"kms:ViaService\":\"ec2.us-east-1.amazonaws.com\"}}",
      "Allow|kms:ReEncryptTo|arn:aws:kms:us-east-1:123456789012:key/*|{\"StringEquals\":{\"kms:ViaService\":\"ec2.us-east-1.amazonaws.com\"}}",
      "Allow|logs:DeleteRetentionPolicy|arn:aws:logs:us-east-1:123456789012:log-group:*:*|",
      "Allow|logs:DescribeLogGroups|*|",
      "Allow|logs:ListTagsForResource|arn:aws:logs:us-east-1:123456789012:log-group:*:*|",
      "Allow|logs:PutRetentionPolicy|arn:aws:logs:us-east-1:123456789012:log-group:*:*|",
      "Allow|rbin:GetRule|arn:aws:rbin:us-east-1:123456789012:rule/*|",
      "Allow|rbin:ListRules|*|",
      "Deny|ec2:DeleteSnapshot|*|{\"Null\":{\"aws:ResourceTag/sre-agent:protect\":\"false\"}}",
      "Deny|ec2:DeleteVolume|*|{\"Null\":{\"aws:ResourceTag/sre-agent:protect\":\"false\"}}",
      "Deny|ec2:DeregisterImage|*|{\"Null\":{\"aws:ResourceTag/sre-agent:protect\":\"false\"}}",
      "Deny|ec2:ReleaseAddress|*|{\"Null\":{\"aws:ResourceTag/sre-agent:protect\":\"false\"}}",
      "Deny|iam:DeleteAccessKey|*|{\"Null\":{\"aws:ResourceTag/sre-agent:protect\":\"false\"}}",
      "Deny|iam:DeleteLoginProfile|*|{\"Null\":{\"aws:ResourceTag/sre-agent:protect\":\"false\"}}",
      "Deny|logs:PutRetentionPolicy|*|{\"Null\":{\"aws:ResourceTag/sre-agent:protect\":\"false\"}}"
    ])
    error_message = "the module's policy differs from the one the product derives"
  }
}

run "one_group_off_removes_its_grants_and_its_deny" {
  command = plan

  variables {
    enable_address_release = false
  }

  assert {
    condition     = !contains(local.protected_writes, "ec2:ReleaseAddress")
    error_message = "the Deny must cover only writes the role is granted"
  }

  assert {
    condition     = !contains(local.any_reads, "ec2:DescribeAddresses")
    error_message = "the address reads must go with the address release"
  }
}

run "the_kms_grants_go_with_the_volume_restore_and_only_through_ec2" {
  command = plan

  assert {
    condition = alltrue([
      for s in jsondecode(data.aws_iam_policy_document.cleanup.json).Statement :
      s.Effect == "Allow" && length([for a in flatten([s.Action]) : a if startswith(a, "kms:")]) > 0
      ? lookup(lookup(s.Condition, "StringEquals", {}), "kms:ViaService", "") == "ec2.us-east-1.amazonaws.com"
      : true
    ])
    error_message = "every KMS grant must be limited to calls EC2 makes"
  }
}

run "ebs_off_removes_the_kms_grants" {
  command = plan

  variables {
    enable_ebs_deletions = false
  }

  assert {
    condition = length([
      for s in jsondecode(data.aws_iam_policy_document.cleanup.json).Statement :
      s if length([for a in flatten([s.Action]) : a if startswith(a, "kms:")]) > 0
    ]) == 0
    error_message = "the KMS grants exist only to restore a volume"
  }
}

run "iam_off_removes_the_policy_reads" {
  command = plan

  variables {
    enable_iam_deletions = false
  }

  assert {
    condition = length([
      for s in jsondecode(data.aws_iam_policy_document.cleanup.json).Statement :
      s if length([for a in flatten([s.Action]) : a if startswith(a, "iam:GetPolicy")]) > 0
    ]) == 0
    error_message = "the customer-managed policy reads belong to the console password check"
  }
}

run "everything_off_leaves_no_statement_but_the_trust" {
  command = plan

  variables {
    enable_iam_deletions            = false
    enable_ebs_deletions            = false
    enable_address_release          = false
    enable_snapshot_image_deletions = false
    enable_log_retention            = false
  }

  assert {
    condition     = length(local.protected_writes) == 0 && length(local.any_reads) == 0
    error_message = "no group on means nothing granted and nothing to deny"
  }
}

# The ExternalId belongs in the trust policy's condition and nowhere a role listing would show it:
# a role description is readable by anyone who can call iam:GetRole or iam:ListRoles.
run "role_description_holds_no_external_id" {
  command = plan

  assert {
    condition     = !strcontains(aws_iam_role.this.description, var.external_id) && strcontains(aws_iam_role.this.description, "SRE Agent")
    error_message = "the role description names the ExternalId, or no longer says which product assumes the role"
  }
}

# AWS refuses a managed policy above 6,144 characters without whitespace and a trust policy above
# 2,048. The longest names and tag key the variables accept still fit.
run "the_longest_inputs_fit_the_policy_limits" {
  command = plan

  variables {
    aws_partition       = "aws-us-gov"
    role_name           = "r234567890123456789012345678901234567890123456789012345678901234"
    protect_tag_key     = "t2345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678"
    enable_verification = false
  }

  assert {
    condition     = length(data.aws_iam_policy_document.cleanup.minified_json) <= 5000 && length(data.aws_iam_policy_document.trust.minified_json) <= 2048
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
