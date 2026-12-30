# aws-readonly

The role SRE Agent assumes to read your AWS account.

Covers the service-wide read surface for workloads, observability and tagging.
Nothing here can create, modify or delete anything in your account. Object
contents stay unreadable, with two opt-in exceptions: the
[CloudTrail log files](#cloudtrail-log-files-from-your-bucket) of your own
account, when you name the bucket, and the contents of your ECR images, when you
turn on [image pull](#reading-what-is-inside-ecr-images).

## Usage

```hcl
module "sre_agent_readonly" {
  source = "github.com/segfaultpw/terraform-sre-agent//modules/aws-readonly?ref=v3.0.0"

  external_id           = "the-value-from-the-settings-page"
  trusted_principal_arn = "arn:aws:iam::111122223333:role/sre-agent-platform"
}
```

## The policies

A managed policy holds at most 6,144 characters without whitespace, so the grants are in up to
three, each attached to the role:

| Policy | Holds | Created |
|---|---|---|
| `policy_name` (`sre-agent-readonly`) | the service groups, `Verification`, `CostExplorerRead` | always |
| `optional_policy_name` (`<policy_name>-optional`) | `ImagePull`, `CloudTrailLogList`, `CloudTrailLogRead`, `CloudTrailLogDecrypt` | when `enable_image_pull` is true or `cloudtrail_log_bucket_arn` is set |
| `logs_policy_name` (`sre-agent-readonly-logs`) | the scoped CloudWatch Logs reads | when `log_group_arns` is set |

AWS lets a role take 10 managed policies by default, so seven are left for your own. A list of ARNs
too long for its policy is refused by Terraform with a message that names the list.

## What each toggle buys you

Wider than the exact calls made today, on purpose. See the repository README
for why. Turning one off is safe: the feature degrades to "no data" rather than
erroring, which is worth knowing, because **an empty page and a missing
permission look the same**. If something reads as empty, check the policy before
concluding there is nothing to report.

| Variable | Default | Feature it powers |
|---|---|---|
| `enable_compute` | `true` | EC2, Auto Scaling (and the autoscaling targets of ECS services, which config drift reads), ECS, EKS, Lambda, Beanstalk and Batch as workloads: capacity planning and most FinOps waste detectors. Also the account's EBS encryption-by-default bit, which the compliance posture scan reads. Without it those pages read as empty. |
| `enable_storage` | `true` | S3, EFS, FSx and Backup *configuration*: lifecycle, versioning, tags. Never object contents. |
| `enable_databases` | `true` | RDS, DynamoDB, ElastiCache, Redshift and MemoryDB metadata and configuration. No data-plane access exists in these actions. |
| `enable_streaming` | `true` | Kinesis, Firehose, MSK, SQS, SNS and EventBridge shape and tags. Never a record or a message. |
| `enable_networking` | `true` | Load balancers, CloudFront, Direct Connect, Global Accelerator, and ACM certificate expiry: where "the service is down" is usually first visible. |
| `enable_waf_read`, `enable_apigateway_read` | `false` | Deprecated since 4.0, no effect, removed in 5.0. SRE Agent no longer reads WAF or API Gateway. They remain so an existing module call keeps planning; setting one to `true` raises a warning and grants nothing. |
| `enable_observability` | `true` | CloudWatch metrics and alarms, Logs (including Insights), CloudTrail lookups, X-Ray, Health and Application Insights: SLIs, log search, "who changed what". |
| `enable_cost` | `true` | Cost Explorer, CUR, budgets, Savings Plans, Compute Optimizer and the Price List: the FinOps pages price from your bill instead of a stored table. |
| `enable_governance` | `true` | Config, Organizations, quotas, resource groups and tagging: resolves ownership across every service at once. |
| `enable_identity_read` | `true` | The IAM inventory behind the Security page's findings, CloudTrail principal resolution, and (since v2.3) the compliance posture scan's credential report and Identity Center reads. Names, policies, key ages, MFA facts and last-used, never credentials. Its `iam:Get*` includes `iam:GetAccountAuthorizationDetails`, which lets the IAM scan read a whole account in a few paged calls instead of several calls per user and role; without it the scan reads each principal itself. |
| `enable_inventory` | `true` | SSM inventory, Secrets Manager metadata (never values), ECR and Step Functions: existence of things the other groups do not name. |
| `enable_verification` | `true` | `iam:SimulatePrincipalPolicy`, scoped to this role's own ARN: the Verify button answers with evidence instead of "unverified". |
| `enable_bedrock` | `false` | Only if you point SRE Agent's AI provider at Bedrock in *your* account. The one block that is not read-only: `InvokeModel` bills you directly. |
| `enable_prometheus` | `false` | Amazon Managed Prometheus: `aps:QueryMetrics`, `aps:GetLabels`, `aps:GetSeries`, `aps:GetMetricMetadata` and `aps:ListRules`, so PromQL runs against your workspaces, and their alerting rules are read, with this role. Read-only; every workspace unless `prometheus_workspace_arns` limits it. Off because most accounts have no workspace. |
| `enable_cost_explorer` | `false` | `ce:GetCostAndUsage` on `*`, which lets SRE Agent's cloud budget read daily spend with a split by service and without credits. See *Cloud budget and Cost Explorer* below. |
| `enable_image_pull` | `false` | `ecr:GetAuthorizationToken`, `ecr:BatchGetImage` and `ecr:GetDownloadUrlForLayer`, so SRE Agent can pull an image and list the packages inside it. **Reads image contents.** See *Reading what is inside ECR images* below. |

### Limiting CloudWatch Logs to chosen log groups

By default `enable_observability` lets SRE Agent read every log group in the
account, which is what makes "search my logs" work without configuration. If a
group holds something it should never read (audit trails, payment payloads),
list the groups it may read instead:

```hcl
module "sre_agent_readonly" {
  source = "github.com/segfaultpw/terraform-sre-agent//modules/aws-readonly?ref=v4.15.0"
  # ...
  log_group_arns = [
    "arn:aws:logs:us-east-1:111122223333:log-group:/aws/lambda/checkout",
    "arn:aws:logs:*:111122223333:log-group:/prod/*", # IAM wildcards work
  ]
}
```

What changes when you set it:

- The Logs reads leave the main policy and go into a **second managed policy**
  (`logs_policy_name`, default `sre-agent-readonly-logs`), created and attached
  only in this case, so a plan that leaves `log_group_arns` unset is exactly what
  it was. The main policy keeps no `logs:` action.
- The actions SRE Agent calls and where each one lives: `FilterLogEvents`,
  `StartQuery`, `GetQueryResults`, `GetLogEvents` and `GetLogGroupFields` are
  limited to the listed groups (and their streams); `DescribeLogGroups` and
  `StopQuery` take no resource in IAM, so they stay on `*`. The other
  `Describe*`, `Get*` and `List*` actions that take a log group
  (`DescribeLogStreams`, `GetLogRecord` and so on) are granted on the listed groups
  only. **Every Logs action that names no log group, apart from those two, is not
  granted at all**, which covers about twenty-five reads (`DescribeQueries`,
  `DescribeQueryDefinitions`, `DescribeResourcePolicies`, `DescribeExportTasks`
  and others). A feature that starts using one of them later works on an unscoped
  install and is denied on a scoped one until this module grants it.
- SRE Agent can still see that your other log groups exist (`DescribeLogGroups`),
  but not what is in them.
- A request against a group you did not list is denied (`AccessDenied`). A Logs
  Insights query names its groups together, so **a query that names even one
  unlisted group is refused as a whole**, not answered for the listed ones.
  Expect the data source to show a denial after an investigation that picked an
  unlisted group.
- The product's **Verify button may show the scoped Logs actions as not granted**.
  It asks IAM to simulate each action against all resources, and an action allowed
  only on particular log groups does not pass that check. Until the product checks
  them against the groups you listed, read the "missing" Logs actions as expected
  when you have set `log_group_arns`.
- AWS caps a managed policy at 6,144 characters without whitespace. Each entry
  costs twice its ARN length plus 8 (the group and its streams): about 28 ARNs of
  100 characters. A longer list is refused at plan time with a message that says
  so; use name wildcards (`log-group:/prod/*`) rather than listing every group.
- `log_group_arns` has no effect when `enable_observability` is false.

### Amazon Managed Prometheus

`enable_prometheus = true` grants `aps:QueryMetrics`, `aps:GetLabels`,
`aps:GetSeries`, `aps:GetMetricMetadata` and `aps:ListRules` (the alerting rules
SRE Agent's alert follow-up reads) on every workspace the role can see; `prometheus_workspace_arns = ["arn:aws:aps:us-east-1:111122223333:workspace/ws-0123abcd"]`
limits it to the ones you list. Nothing in the group can write, remote-write or
delete.

### Cloud budget and Cost Explorer

`enable_cost_explorer = true` adds one statement, `CostExplorerRead`, which allows
`ce:GetCostAndUsage` on `*` (the action supports no resource scoping). SRE Agent's cloud budget
uses it to read your daily spend with a split by service and with credits excluded.

**AWS charges 0.01 USD for each Cost Explorer API request.** SRE Agent makes at most 10 a day for
an account, so the most it can add to your bill is about 0.10 USD a day, and usually far less.

Without it the cloud budget reads the free CloudWatch billing metric (`AWS/Billing` in
`us-east-1`). The reads that needs, `cloudwatch:GetMetricStatistics` and `cloudwatch:ListMetrics`,
are covered by the `cloudwatch:Get*` and `cloudwatch:List*` actions of `enable_observability`
(on by default). That metric has no split by service and includes credits.

`enable_cost` (on by default) already grants `ce:Get*`, which covers `ce:GetCostAndUsage`, so
for a default plan this input changes what is granted by nothing. It matters when you set
`enable_cost = false`, for example to keep Budgets, Savings Plans and Compute Optimizer out
of the role, and still want the cloud budget's spend read. Off by default: a plan that does not
set it renders the policy it always did.

### Reading what is inside ECR images

`enable_image_pull = true` adds one statement, `ImagePull`, in the optional policy, which allows
`ecr:GetAuthorizationToken`, `ecr:BatchGetImage` and `ecr:GetDownloadUrlForLayer` on `*`. With it
SRE Agent pulls an image and lists the packages inside it, so vulnerabilities are matched against
what the image really holds.

**This is read access to your image contents**, so it is off by default. For each pull SRE Agent
assumes the role again with a session policy that allows those three actions on that one
repository, for 900 seconds. The pulled layers leave your account; a pull from another region or
over the internet is billed to you as data transfer. An account connected with access keys is
never pulled.

Without it those images are listed as not covered for content reading, and are checked with ECR's
own scan results only (`ecr:DescribeImageScanFindings`, part of `enable_inventory`). The
statement does not depend on `enable_inventory`.

### EKS clusters and their workloads

`enable_compute` (`eks:ListClusters`, `eks:DescribeCluster`) together with
`enable_observability` (`cloudwatch:ListMetrics`) is all SRE Agent needs to list
your EKS clusters and the workloads in them: workload names, namespaces and
clusters come from Container Insights' metric dimensions, with no kubeconfig.
Container Insights must be enabled on the cluster. Reading the cluster's own
API (security findings, live Kubernetes resources) is authorised separately by
the cluster's RBAC, so apply `kubernetes-rbac` as well if you want those.

### A note on `ec2:Describe*`

This includes `DescribeInstanceAttribute`, which can return an instance's user
data. If your bootstrap scripts embed secrets, that is worth knowing before you
apply. The fix is to stop embedding them, but you should make that call
knowingly rather than discover it later.

### CloudTrail log files from your bucket

SRE Agent's hourly security sweep, and the FinOps creator lookup, can read the
files your trail delivers to S3 instead of asking `LookupEvents` page by page.
Unset (the default), nothing below is granted and the policy is what it was.

```hcl
module "sre_agent_readonly" {
  source = "github.com/segfaultpw/terraform-sre-agent//modules/aws-readonly?ref=v4.17.0"
  # ...
  cloudtrail_log_bucket_arn = "arn:aws:s3:::example-trail-logs"
  cloudtrail_log_prefix     = "audit" # the part before AWSLogs/, empty when the trail has none
  # cloudtrail_organization_id  = "o-a1b2c3d4e5" # organization trails only
  # cloudtrail_log_kms_key_arns = ["arn:aws:kms:us-east-1:111122223333:key/1234abcd-12ab-34cd-56ef-1234567890ab"]
}
```

Set the same bucket, prefix, bucket region and organization id on the CloudTrail
source in SRE Agent (Settings, Data sources).

What is granted, and why (in the optional policy):

| Statement | Grant | Why |
|---|---|---|
| `CloudTrailLogList` | `s3:ListBucket` on the bucket, with `s3:prefix` like `[prefix/]AWSLogs/[organization id/]<account>/CloudTrail/*` | To find the files delivered in an hour. |
| `CloudTrailLogRead` | `s3:GetObject` on `<bucket>/[prefix/]AWSLogs/[organization id/]<account>/CloudTrail/*` | To read them. This is the only object content the role can read. |
| `CloudTrailLogDecrypt` | `kms:Decrypt` on the keys in `cloudtrail_log_kms_key_arns` | For an encrypted trail. Not created when the list is empty. |

`<account>` is the account the module is applied in, read from the AWS provider.
No other account's folder is granted, nor the `CloudTrail-Digest`,
`CloudTrail-Insight` and other sibling folders.

Two things to know:

- `enable_storage` (on by default) already grants `s3:ListBucket` on every
  bucket, so with it on the prefix condition does not narrow the listing: it
  limits the role only when `enable_storage = false`. `s3:GetObject` is granted
  by nothing but this input.
- With `enable_storage = false`, SRE Agent's Verify button may show
  `s3:ListBucket` on the bucket as not granted: it asks IAM to simulate the
  action without a prefix, which a prefix condition does not match. The listing
  itself works. It is an optional permission there.

Keep `enable_observability` on: each hour SRE Agent checks the files against two
pages of `LookupEvents`, and reads through `LookupEvents` when it cannot.

The trail must record **all management events, reads included**. A write-only
trail, one region, or excluded KMS events look like a quiet account, and the
hourly check finds that out.

#### What this module does not change

The key and, for a bucket in another account, the bucket are yours to edit. An
encrypted trail's **key policy** must allow the role too:

```json
{
  "Sid": "SreAgentReadsTrail",
  "Effect": "Allow",
  "Principal": { "AWS": "arn:aws:iam::111122223333:role/sre-agent-readonly" },
  "Action": "kms:Decrypt",
  "Resource": "*",
  "Condition": { "Null": { "kms:EncryptionContext:aws:cloudtrail:arn": "false" } }
}
```

A **bucket in another account** also needs a bucket policy with these two
statements (add the prefix and, for an organization trail, the organization id
before the account):

```json
[
  {
    "Effect": "Allow",
    "Principal": { "AWS": "arn:aws:iam::111122223333:role/sre-agent-readonly" },
    "Action": "s3:ListBucket",
    "Resource": "arn:aws:s3:::example-trail-logs"
  },
  {
    "Effect": "Allow",
    "Principal": { "AWS": "arn:aws:iam::111122223333:role/sre-agent-readonly" },
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::example-trail-logs/AWSLogs/111122223333/CloudTrail/*"
  }
]
```

## Upgrading to 4.15

The role's description no longer contains your ExternalId (it used to read
`Read-only access for SRE Agent (<the ExternalId>)`). The ExternalId identifies
your organization to the role's trust policy; it is not a credential and it never
changes. Keeping it out of the description simply stops it being broadcast to
everyone who can call `iam:GetRole` or `iam:ListRoles` and into CloudTrail and
AWS Config. The trust policy condition still holds it, and is the only place the
modules write it. The same change applies to `aws-cleanup`, `aws-iam-hygiene`
and `aws-ssm-remediation`.

`terraform plan` shows **one in-place update per role** (`~ description`,
`UpdateRoleDescription`): the role is not replaced, its ARN and sessions are
untouched, and nothing it grants changes. The old description stays in your
CloudTrail and Terraform state history.

## Inputs

| Name | Type | Default | Required |
|---|---|---|:--:|
| `external_id` | `string` | | yes |
| `trusted_principal_arn` | `string` | | yes |
| `role_name` | `string` | `"sre-agent-readonly"` | no |
| `policy_name` | `string` | `"sre-agent-readonly"` | no |
| `optional_policy_name` | `string` | `null` (`<policy_name>-optional`) | no |
| `logs_policy_name` | `string` | `"sre-agent-readonly-logs"` | no |
| `max_session_duration` | `number` | `3600` | no |
| `permissions_boundary_arn` | `string` | `null` | no |
| `tags` | `map(string)` | `{}` | no |
| `log_group_arns` | `list(string)` | `null` (every log group) | no |
| `prometheus_workspace_arns` | `list(string)` | `null` (every workspace) | no |
| `cloudtrail_log_bucket_arn` | `string` | `null` (no object is readable) | no |
| `cloudtrail_log_prefix` | `string` | `""` | no |
| `cloudtrail_organization_id` | `string` | `null` | no |
| `cloudtrail_log_kms_key_arns` | `list(string)` | `[]` (at most 10) | no |
| `enable_*` (`enable_image_pull` included) | `bool` | see table above | no |

## Outputs

| Name | Description |
|---|---|
| `role_arn` | Paste into the AWS data source in SRE Agent |
| `role_name` | Name of the created role |
| `policy_arn` | ARN of the main attached policy |
| `optional_policy_arn` | ARN of the policy with the image pull and CloudTrail log grants (null unless one is on) |
| `logs_policy_arn` | ARN of the second, log-scoped policy (null unless `log_group_arns` is set) |
| `enabled_services` | What you granted, for confirmation (`cloudtrail_log_files` when a log bucket is set, `image_pull` when image pull is on) |
