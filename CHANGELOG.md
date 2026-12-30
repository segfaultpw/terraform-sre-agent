# Changelog

Semantic versioning. **Read this before upgrading**: with these modules a minor
bump can widen access to your account, and that should be a decision rather
than a `terraform apply`.

- **major**: variables changed, or permissions removed
- **minor**: a permission added, because the product gained a feature needing it
- **patch**: documentation, validation, formatting; no change to what is granted

## [4.18.1]

The policies fit AWS's size limits with every input the variables accept. **Nothing more and nothing
less is granted.** In `aws-readonly`, the longest inputs with every optional grant on rendered a main
policy above the 6,144 characters AWS allows, so the apply failed.

**Upgrading `aws-readonly`:** if neither `enable_image_pull` nor `cloudtrail_log_bucket_arn` is set,
the plan shows no change. Otherwise it shows **2 to add, 1 to change, 0 to destroy**: a second policy
and its attachment are added, and the main policy is updated in place to drop the statements that
moved. Terraform attaches the new policy before it updates the old one, so the role keeps every grant
during the apply. Whoever applies it needs `iam:CreatePolicy` for the new policy name.

### Fixed
- `aws-readonly`: `ImagePull` and the `CloudTrailLog*` statements are in a second managed policy,
  `<policy_name>-optional` (new input `optional_policy_name`, new output `optional_policy_arn`),
  created only when one of them is on. **`policy_arn` no longer carries those statements**: if you
  attach the module's policy to anything else, attach `optional_policy_arn` too. The module now
  attaches at most three policies to the role (main, optional, logs) of the 10 AWS allows by default.
- `aws-readonly`: a `prometheus_workspace_arns` or `cloudtrail_log_kms_key_arns` list too long for
  its policy is refused at plan time with a sentence that says what to shorten.
- `aws-ssm-remediation`: `allowed_documents` and `target_instance_tags` too long for the policy are
  refused at plan time.
- `verifier` and `fix-runner`: an `ecr_repository_arns` list (and, for `fix-runner`, a set of secret
  ARNs) too long for the execution role's inline policy is refused at plan time.
- `aws-cleanup` and `aws-iam-hygiene`: `protect_tag_key` is held to the 128 characters AWS allows.
- `aws-readonly`, `aws-cleanup`, `aws-iam-hygiene`, `aws-ssm-remediation`: an `external_id` or
  `trusted_principal_arn` too long for the trust policy is refused at plan time.

## [4.18.0]

The `aws-readonly` module grants every read action SRE Agent's own read-only role asks for. It
gains one default grant and one optional input, `enable_image_pull`, which is off by default.
**A plan that sets nothing new shows one in-place change to the policy**: the one action below.

### Added
- `aws-readonly`: `application-autoscaling:DescribeScalableTargets` in the `Compute` statement
  (`enable_compute`, default true). Config drift reads it to know which ECS desired counts an
  autoscaler sets. **A permission added for every plan with `enable_compute` on**, which is why
  this is a minor version. Read-only.
- `aws-readonly`: `enable_image_pull` (default false) adds one statement, `ImagePull`, which allows
  `ecr:GetAuthorizationToken`, `ecr:BatchGetImage` and `ecr:GetDownloadUrlForLayer` on `*`. SRE
  Agent uses them to pull an ECR image and list the packages inside it: the token authenticates to
  the registry, and the other two fetch the image's manifest and its layers. **This lets the role
  read image contents, and only when you turn it on.** Without it those images are listed as not
  covered for content reading and are checked with ECR's own scan results only.

## [4.17.0]

A new module, `aws-alarm-events`, and four optional inputs on `aws-readonly`, all of them off by
default. **A plan that sets none of the new inputs changes nothing**: the policy it renders is byte
for byte the one before.

### Added
- `aws-readonly`: `cloudtrail_log_bucket_arn` (default null), `cloudtrail_log_prefix` (default empty),
  `cloudtrail_organization_id` (default null) and `cloudtrail_log_kms_key_arns` (default empty), so
  SRE Agent's hourly security sweep and FinOps creator lookup can read the log files your trail
  delivers to S3. **A permission added, and only when you set the bucket**, which is why this is a
  minor version. With it the role gets `s3:ListBucket` on that bucket, limited by `s3:prefix` to this
  account's `CloudTrail/` folder, and `s3:GetObject` on the objects in that folder; each listed KMS
  key adds `kms:Decrypt` on that key. **This is the first and only object content the role can read.**
  `enable_storage` (on by default) already grants `s3:ListBucket` on every bucket. The key policy of
  an encrypted trail, and the bucket policy of a bucket in another account, stay yours to edit: the
  module README has both. The settings without the bucket are refused at plan time.
- `aws-alarm-events`: an EventBridge rule for CloudWatch alarm state changes (all but
  `TargetTracking-` alarms), an SNS topic that the rule may publish to, and an HTTPS subscription to
  your CloudWatch webhook with raw message delivery off. It grants SRE Agent nothing. The webhook URL
  is a secret and is kept in your Terraform state. Example: `examples/aws-push-sources`.

## [4.16.0]

The `aws-readonly` module gains one optional input, `enable_cost_explorer`, which is off by default.
**A plan that does not set it changes nothing**: the policy it renders is byte for byte the one 4.15.0
rendered.

### Added
- `aws-readonly`: `enable_cost_explorer` (default false) adds one statement, `CostExplorerRead`, which
  allows `ce:GetCostAndUsage` on `*` (the action supports no resource scoping). SRE Agent's cloud budget
  uses it to read daily spend with a split by service and with credits excluded. **A permission added,
  and only when you turn it on**, which is why this is a minor version. **AWS charges 0.01 USD for each
  Cost Explorer API request**; SRE Agent makes at most 10 a day for an account. Without it the cloud
  budget reads the free CloudWatch billing metric (`AWS/Billing` in `us-east-1`, covered by the
  `cloudwatch:GetMetricStatistics` and `cloudwatch:ListMetrics` reads of `enable_observability`), which has
  no split by service and includes credits. Read-only. `enable_cost` (default true) already grants
  `ce:Get*`, which covers this action, so the input matters when you set `enable_cost` to false.

## [4.15.0]

The `aws-readonly` module gains optional inputs and the four AWS role modules stop writing your
ExternalId into the role's description. **A plan that sets none of the new inputs shows one in-place
change per role (`~ description`) and nothing else.** The policy a default plan renders is
byte for byte the one 4.14.1 rendered.

### Changed
- `aws-readonly`, `aws-cleanup`, `aws-iam-hygiene`, `aws-ssm-remediation`: **the ExternalId is no
  longer written into the role's `description`.** The ExternalId identifies your organization to the
  role's trust policy: it is not a credential and it never changes. A description is readable by
  anyone who can call `iam:GetRole` or `iam:ListRoles` and appears in CloudTrail, AWS Config
  snapshots and inventory tools, so keeping the id out of it simply stops it being broadcast
  there. The trust policy's `sts:ExternalId` condition holds it and is the only place the modules now
  write it. The new descriptions say what the role is for and that the SRE Agent platform assumes
  it. Upgrading shows **one in-place update per role** (`aws_iam_role.description` updates through
  `UpdateRoleDescription`; the role is not replaced, its ARN, sessions and permissions are
  untouched). The old description stays in your CloudTrail and Terraform state history.
  `external_id` stays a plain, non-sensitive variable: Terraform still prints a trust policy in a
  plan whatever the mark, so it would only suggest protection it does not give.

### Added
- `aws-readonly`: `log_group_arns` (default null, every log group, today's behaviour). When set,
  the CloudWatch Logs reads move out of the main policy into a **second managed policy**
  (`logs_policy_name`, default `sre-agent-readonly-logs`, created and attached only in this case, so
  an unset plan is unchanged). The actions SRE Agent calls: `FilterLogEvents`, `StartQuery`,
  `GetQueryResults`, `GetLogEvents` and `GetLogGroupFields` apply only to the listed groups and
  their streams; `DescribeLogGroups` and `StopQuery` take no resource in IAM and stay on `*` (the
  names of your other groups stay visible, their contents do not). The other `Describe*`, `Get*` and
  `List*` actions that take a log group are granted on the listed groups only, and **every Logs
  action that names no log group, apart from those two, is not granted** (about twenty-five reads such
  as `DescribeQueries` and `DescribeResourcePolicies`; the product calls none of them today). **Setting
  it narrows access**: a request against an unlisted group is denied, and a Logs Insights query that
  names even one unlisted group is refused as a whole. The product's Verify button may show the scoped
  Logs actions as not granted until it checks them against the groups you listed. AWS caps a managed
  policy at 6,144 characters, so a list longer than about 28 ARNs of 100 characters is refused at plan
  time with a message that suggests name wildcards. An empty list and a value that is not a log group
  ARN are refused. No effect while `enable_observability` is false. New output `logs_policy_arn`.
- `aws-readonly`: `enable_prometheus` (default false) grants `aps:QueryMetrics`, `aps:GetLabels`,
  `aps:GetSeries`, `aps:GetMetricMetadata` and `aps:ListRules` (the alerting rules, `GET
  /api/v1/rules`, which SRE Agent's alert follow-up reads) for Amazon Managed Prometheus, on every
  workspace unless `prometheus_workspace_arns` (default null, `*`) lists workspace ARNs. **A permission
  added, and only when you turn it on**, which is why this is a minor version. Read-only: there is no
  write action in the group.

## [4.14.1]

The default `image` of the `fix-runner` module is now the `sre-agent-opencode` **v2.7.1** runner
(`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:d33769851b2351851bec429efedf4d59e0761f8ed772b4d65cbc3eca1017de46`).
A plan that does not set `image` changes one thing: the task definition's image. Nothing granted
changes, which is why this is a patch version.

### Changed
- `fix-runner`: the default `image` moves from the v2.7.0 runner to v2.7.1. The newer runner masks
  more forms of a credential in the words of an AI provider's refusal before it reports them
  (unassigned and filler characters inside a key, a name percent encoded twice), and tells more
  refusals apart, an HTTP 403 about a model or a security token among them (the runner's v2.7.1
  changelog lists each).

## [4.14.0]

The `fix-runner` module can give the runner a second model and key. A plan that does not set
`model_fallback` or `image` changes one thing: the task definition's image, which moves to the
v2.7.0 runner.

The default `image` is now the `sre-agent-opencode` **v2.7.0** runner
(`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:a66462ff1d33acf136e5c9bbb7f2e8ca5f5cc43391b4d842a972969c9119eab7`),
which the new variable needs: an older image ignores `SRE_MODEL_FALLBACK` and
`SRE_MODEL_FALLBACK_KEY`. v2.7.0 also carries a security fix (the runner never runs git inside a
repository an agent left in a submodule path or nested below the checkout), so a plan that pins
`image` to an older digest should move it.

### Added
- `fix-runner`: `model_fallback = { model, key_secret_arn }` (default null). The model becomes
  `SRE_MODEL_FALLBACK` (plain environment) and the key's secret becomes `SRE_MODEL_FALLBACK_KEY` (a
  container secret, never plain environment). **The execution role may read one more secret when the
  variable is set**, which is why this is a minor version. When the first model's provider refuses a
  request before anything was changed, the runner runs it again on this model on the same machine.
  Two plan-time refusals: a model whose provider prefix the runner does not map, and the same model
  with the same key secret as `sre_model`. The same provider on another account, and the same secret
  with another model, are allowed.
- `fix-runner`: `provider_key_secret_arns` admits `OPENCODE_API_KEY`, the key of the `opencode`
  provider, by that exact name. It was refused before, because the whole `OPENCODE_` prefix is.
  Every other `OPENCODE_`, `SRE_` and `AWS_` name is still refused.

### Changed
- `fix-runner`: the default `image` moves from the v2.5.0 runner to v2.7.0, so a plan that does not
  set `image` replaces the task definition. Two behaviours of that runner reach every install,
  with or without `model_fallback`: in a run of a model whose provider prefix the runner maps, the
  agent holds only that model's provider key, so another key in `provider_key_secret_arns` (one a
  build tool reads, say) no longer reaches the agent; and a repository the agent leaves in a
  submodule path or under an ignored directory is removed when the run ends and named in the
  report.
- `fix-runner`: `extra_environment` also refuses `SRE_MODEL_FALLBACK`, which the module sets itself
  (`SRE_MODEL_FALLBACK_KEY` was already refused there by the rule on credential names). A
  configuration that carried it now fails to plan: use `model_fallback`.

## [4.13.2]

No change to what the module grants. A test now pins that the identity group's `iam:Get*` covers
`iam:GetAccountAuthorizationDetails`, which the IAM scan uses to read an account in a few paged calls, and
that the observability group's `cloudwatch:Get*` covers `cloudwatch:GetMetricData`, which Capacity and
FinOps use to read many series in one call. The `aws-readonly` README names the first.

## [4.13.1]

No change to what the module creates or grants: the same module as 4.13.0, whose CI could not finish.
The `fix-runner` test suite is now five files and the CI job runs each file in its own
`terraform test` process, because one process over all of them outgrew a hosted runner's memory and
was killed. Use 4.13.1 rather than 4.13.0.

## [4.13.0]

The `fix-runner` module can scale the runner to zero, run several requests at once in a task, and
hand the agent AWS credentials that expire with the request. A plan that sets none of the new
variables is unchanged: same service, same task definition, same task role.

The new behaviour needs the `sre-agent-opencode` **v2.5.0** runner image or newer, which is now the
default `image` (the multi-architecture index, pinned by digest,
`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:6106650ffc929020021df7a50365826ec615652ba8fada26d4bf5695ab0143fd`).
Setting `image` to an older digest keeps the plan valid, and an older image ignores the new
variables.

### Added
- `fix-runner`: `scaling = { min_runners, max_runners, idle_minutes }` (default null, the fixed
  fleet). It adds a Node 24 Lambda function (`nodejs24.x`), run every minute, that asks SRE Agent how much
  work is waiting (`GET /api/fix_runner/demand`, counts only) and sets the service's desired count to
  `clamp(ceil((pending + running) / concurrency), min_runners, max_runners)`. It scales out at once
  and scales in only after `idle_minutes` with nothing pending or running, after asking for the
  demand once more right before lowering the count. Scaling out never depends on the SSM parameter
  that keeps the idle clock: if it cannot be read or written the service still scales out, never
  scales in, and the invocation fails at its end. A lowered `max_runners` applies on the next tick
  even while work arrives. The function logs error names and HTTP statuses only, never an error's
  message, and refuses an API key that has a space or line break inside it. A CloudWatch alarm on
  the function's errors (notifying `alarm_actions`) shows a scaler that cannot reach SRE Agent,
  cannot read the key, cannot start tasks or cannot use its SSM parameter. **Cold start:** with
  `min_runners = 0` the first request after an idle spell waits about a minute for a Fargate task to start and pull the image; `min_runners = 1` keeps one warm.
  **Limit:** tasks still receive the long-lived API key from `api_key_secret_arn`, as before;
  handing tasks an expiring token instead is a follow-up. The function runs outside any VPC, so SRE
  Agent must be reachable from the internet. `ecs:UpdateService` is granted on the whole service
  and task protection on every task of the cluster; see the README.
- `fix-runner`: `concurrency` (1 to 8, default 1) sets `SRE_CONCURRENCY`: that many requests at
  once in each task, each worker with its own workspace under the per-instance layout. A plan-time
  check warns when the task is smaller than about 1 vCPU and 2 GiB per worker.
- `fix-runner`: `agent_aws_role_arn` (default null) sets `SRE_AGENT_AWS_ROLE_ARN`: the runner assumes
  that role for each request and gives the agent its credentials, which end with the request. Needs
  `agent_aws_access = true`.
- `fix-runner`: `alarm_actions`, the notification targets of the scaler's alarm.
- `fix-runner`: output `scaler_function_name`; README sections "Scaling to zero", "Concurrency" and
  "Hooks" (`SRE_HOOKS_DIR` through `extra_environment`, which must be an absolute path outside
  `/workspace`).

### Changed
- `fix-runner`: permissions. With `agent_aws_role_arn` the task role may call `sts:AssumeRole` on
  exactly that role, and the role's own trust policy must name the task role. With `scaling` the
  task role may call `ecs:GetTaskProtection` and `ecs:UpdateTaskProtection` on the tasks of its
  cluster, so a task that holds a request is not stopped by a scale-in. Neither is added otherwise.
- `fix-runner`: the service is now `aws_ecs_service.this[0]`; a `moved` block carries existing state
  over, so the upgrade replaces nothing. With `scaling` the service is `aws_ecs_service.scaled`,
  named `<name_prefix>-scaled`, and Terraform ignores its `desired_count`, which the scaler owns;
  switching an existing deployment between the fixed fleet and `scaling` replaces the service once.
- `fix-runner`: `extra_environment` refuses `SRE_CONCURRENCY` and `SRE_AGENT_AWS_ROLE_ARN` (the
  module sets them) and an `SRE_HOOKS_DIR` that is relative or under `/workspace`.
- `fix-runner`: the module now requires the `hashicorp/archive` provider (>= 2.0), which zips the
  scaler; run `terraform init -upgrade` if your lock file predates it.
- `fix-runner`: `scaling` needs the AWS provider 6.21.0 or newer (the scaler runs on `nodejs24.x`); a
  fixed fleet is unaffected.

## [4.12.0]

The `fix-runner` module runs the **v2.4.1** runner image: a run on a workspace volume that is EFS no
longer fails with `Error: locking protocol`. opencode keeps its sessions in a SQLite database
opened in WAL mode, which a network file system cannot serve, and the agent's home (and so the
database) is on the volume. The runner now keeps that one database in a directory of its own run on
the task's ephemeral disk and removes it with the run; the agent's installed tools, caches and notes
stay on the volume.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v2.4.1 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:da9bff6125ddb5ffb30fc4ce4ec6c6f7df6860461548a50dc0cccdb5f3c1d96f`).
  No permission or variable changes. `ephemeral_storage_gib` (default and floor 21) already
  holds `/tmp`, where the database directories are made.

## [4.11.0]

The `fix-runner` module runs the **v2.4.0** runner image: a change asked for on an open pull
request (a comment on the pull request, a request from Slack or a card, or SRE Agent revising its
own pull request) of a repository set to your runner is made by your runner. It pushes one commit
onto the pull request's own branch, never forced, or opens the replacement pull request SRE Agent
decides, closing the old one, with the runner's existing GitHub credential. Until SRE Agent ships
the release that hands these changes out, the runner behaves exactly as v2.3.0.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v2.4.0 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:251e5673234e09e1c6efbe3ca3104e0fec6dd0a9fe54ea0e1743fca2bf05fac9`).
  No permission or variable changes.

## [4.10.0]

The `fix-runner` module runs the **v2.3.0** runner image: a fix pull request opens ready for review
or as a draft as the draft setting of your GitHub integration in SRE Agent says (and a repository's
own override, when it has one), instead of always as a draft. A change that touches CI
configuration still opens as a draft, and its body says why.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v2.3.0 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:36a476c4ff1fcee7215653c83e9e5098af1b0d790e475dd48842e74b4aa0aeeb`).
  No permission or variable changes.

## [4.9.0]

The `fix-runner` module runs the **v2.2.0** runner image. While a runner works on a request it
reports in every minute, so when a runner stops, crashes or loses its network, SRE Agent moves the
request on within minutes: to another of your runners, then to SRE Agent's own runner when the
repository allows it, instead of waiting out a long timeout. A failed run also tells SRE Agent what
went wrong, so the request says it in a plain sentence.

### Security
- The runner applies its protected paths rule to a changed file whose name holds a non-ASCII or
  special character. Older runners read such a name quoted, so a workflow file named that way under
  `.github/` passed the rule; that mattered only when the runner's GitHub credential may write
  workflows (an `SRE_GITHUB_TOKEN` with the `workflow` scope, or an App installation granted
  Workflows). Upgrade to this release.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v2.2.0 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:b6a70ef638a64ddddfa660d5d2224f0004cef4a622d13552bb1ab3e75e4f90eb`).
  No permission or variable changes.

## [4.8.0]

The `fix-runner` module runs the **v2.1.0** runner image: the pull request title and the commit
headline are a Conventional Commits header of at most 72 characters, cut at a word: the title the
request names when it names one, else the agent's own valid title, else the one SRE Agent sends.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v2.1.0 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:3f13c22f54cdbc5933580e303d60637e9f625c5af55ce598b1c22bb5257ec76b`).
  No permission or variable changes.

## [4.7.0]

The `fix-runner` module runs the **v2.0.0** runner image. The runner works as in v1.9.0; the
major moves because `sre-agent-opencode` v2.0.0 removed its GitHub Actions workflow, which this
module never used. Runner images pin by digest, so nothing you pull changes besides the image.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v2.0.0 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:ad2f4380d5795f27db4c836e3b3258fc28ad4442bf5491903926ba59a60b4229`).
  No permission or variable changes.

## [4.6.0]

The `fix-runner` module runs the **v1.9.0** runner image: under the account split (the container
model, a root runner) the pull request step works end to end, because the pull request body
is the runner account's own file; the commit subject and the pull request title come from the
request when SRE Agent sends one; and "Run a test job" checks the pull request step too.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v1.9.0 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:d210915fdd95204ff9d8f8e0562c31fd66d267bf5945cf2ff20df122912c6088`).
  No permission or variable changes.

## [4.5.0]

The `fix-runner` module runs the **v1.8.0** runner image: opencode's own server log is forwarded
into the runner's log group (every line prefixed `opencode:`, redacted and bounded), and every
process the runner starts carries a `PWD` matching its working directory, so the agent session
roots at the repository checkout instead of the container's workspace.

### Changed
- `fix-runner`: the default `image` is the `sre-agent-opencode` v1.8.0 multi-architecture index,
  pinned by digest
  (`ghcr.io/segfaultpw/sre-agent-opencode-runner@sha256:1eb3de2c27ea8eb35e5bb6d845ed626924d897d8565cac9779ad7c6cf12f0c60`);
  the v1.8.0 image is required for the log forwarding and the working-directory fix. No permission
  or variable changes.

## [4.4.0]

The `fix-runner` module can run the self-hosted fix runner with a **GitHub App** instead of static
tokens: the runner holds the App's id and private key and mints a short-lived installation token
for each request (its own to clone and push, a second for the agent that is `contents` read-only on
the request's repository alone), so no long-lived GitHub credential sits in the task at all.

### Added
- `fix-runner`: `github_app_id` and `github_app_private_key_secret_arn` select App mode. The task
  definition sets `SRE_GITHUB_APP_ID` as a plain value (the id is not a secret) and injects
  `SRE_GITHUB_APP_PRIVATE_KEY` from the secret; in that mode neither `SRE_GITHUB_TOKEN` nor
  `SRE_AGENT_GITHUB_TOKEN` exists. GitHub authentication is one shape exactly: this pair, or
  `github_token_secret_arn` (which `agent_github_token_secret_arn` complements); both together and
  neither at all are refused at plan time, as is the App's id without its key and the key without
  its id. The secret's value is the private key PEM exactly as the `.pem` file GitHub lets you
  download, newlines and all; the runner needs no encoding. App mode needs the `sre-agent-opencode`
  **v1.7.0** runner image or newer; pass its digest as `image` when the default is older.
- `fix-runner`: `extra_environment` refuses `SRE_GITHUB_APP_ID` in App mode (the module sets it),
  and `SRE_GITHUB_APP_PRIVATE_KEY` is refused in every mode as a credential-shaped name. The App's
  private key never enters the agent's environment, and the agent's GitHub token in App mode is
  minted per run and cannot push.

Nothing existing changes in the token shape: the module plans exactly what it did in 4.3.1.

## [4.3.1]

### Fixed
- `fix-runner`: the pool's image refusal compares the digest, not the whole reference. The image
  variable accepts a `name:tag@sha256:...` spelling and a mirror's name, and the v1.5.0 digest
  under either form is one a pool cannot lease (it sends no instance id, so two tasks would be
  one runner to the queue and every job twice), so that digest is refused in a pool however it is
  spelled. Both spellings are pinned by tests.

## [4.3.0]

The `fix-runner` module can run the self-hosted fix runner as a pool: several Fargate tasks on the
one workspace volume, each leasing its own jobs, so a request is answered while another task is
busy on a long checkout or a big run. The self-hosted fix runner is a plan feature
(`self_hosted_fix_runner`).

### Added
- `fix-runner`: `runner_count` (default `1`). At `1` nothing changes: one task, the same task
  definition as 4.2.0, replaced stop-first. Above `1` the service runs that many tasks and the task
  definition sets `SRE_WORKSPACE_PER_INSTANCE=1` and `SRE_MEMORY_ROOT=/workspace/memory`: each task
  works in its own directories on the shared volume (its clones, git directories, agent homes and
  scratch under `instances/<its instance id>`), while the memory stays one shared tree the runner's
  per-repository locks guard, so two tasks never write the same notes at once and a request whose
  repository is busy on another task is answered honestly rather than waited on. The queue leases
  each job to the runner instance that collects it, and no other instance is offered that job until
  the lease ends, which is what makes two tasks on one API key safe. A deployment never runs more
  tasks than the count at once and replaces them one at a time, so each task has the replacement gap
  one task always had. Raise the count through the variable, never by editing the service's desired
  count outside Terraform. A pool needs the `sre-agent-opencode` **v1.6.0** runner image or newer:
  an older image sends no instance id, so the queue cannot lease, every job is offered to every
  task, and two tasks can take the same request and do it twice.
- `fix-runner`: `extra_environment` refuses `SRE_WORKSPACE_PER_INSTANCE` and `SRE_MEMORY_ROOT`
  when `runner_count` is above `1` (the module sets both for the pool); at `1` they stay the
  operator's, so a single task can still opt into the split workspace on its own.

Nothing existing changes at the default count: the module plans exactly what it did in 4.2.0.

## [4.2.0]

The `fix-runner` module runs SRE Agent's self-hosted fix runner on ECS Fargate in your own account.
The runner answers fix requests with your model key and opens the pull request with your GitHub
token; SRE Agent never connects to your account. The self-hosted fix runner is a plan feature
(`self_hosted_fix_runner`).

### Added
- `fix-runner`: a new module. It creates one Fargate service (desired count 1, replaced stop-first,
  no load balancer, no inbound rule), an encrypted EFS volume mounted at `/workspace` through one
  access point, so clones, the agent's per-repository homes and its notes survive a replaced task,
  an S3 bucket the notes are mirrored to (versioned, SSE-S3, every public access block, TLS only),
  or an existing bucket you name, a log group, and, unless you pass your own, a VPC with a NAT
  gateway and an ECS cluster. The image defaults to the `sre-agent-opencode` v1.5.0 runner pinned
  by its multi-architecture digest; a tag is refused.
- The **task role** grants the workspace volume through the one access point
  (`elasticfilesystem:ClientMount`, `ClientWrite` and `ClientRootAccess`, the last because the
  container starts as root and switches to its two accounts itself), list, get, put and delete on
  the memory prefix only, `kms:Encrypt`, `kms:Decrypt` and `kms:GenerateDataKey` on
  `memory_bucket_kms_key_arn` only when you set it, and exactly the policies in
  `extra_policy_arns`. The **execution role** writes the log stream, reads the named secrets
  (`kms:Decrypt` through Secrets Manager on `secrets_kms_key_arn` when you set it) and pulls from
  `ecr_repository_arns` when you set them. Nothing is granted on every resource.
- The agent holds no AWS credentials unless you set `agent_aws_access = true`, which gives it
  everything the task role holds. `agent_github_token_secret_arn` gives the agent a token of its
  own (for example read-only); left unset, the agent holds the runner's token, which can push.
  The module README's "What the agent can reach" says what the two accounts and the scrub stop and
  what they do not; read it before you grant the task role anything.
- Inputs that refuse what would move the boundary: `extra_environment` refuses credential-shaped
  names, the variables the module sets, `SRE_ONCE` and the names that change what the runner and
  the agent run (`PATH`, `HOME`, `LD_*`, `GIT_*`, `OPENCODE_*` and others), and a setup script
  outside the image; `extra_egress_ports` opens more outbound TCP ports, 443 always being open.

Nothing existing changes: the module only adds resources when you apply it.

## [4.1.0]

The `verifier` module serves SRE Agent's customer-run verifier. SRE Agent has published a verifier
image for each of the six runtimes (the module README lists the current digests), and the feature
is lit per organization: a plan that includes code improvement, turned on for the organization. A
poller of an organization where it is not lit is answered `403 feature_not_available` and backs
off.

### Added
- `verifier`: a new module, the customer-run verifier. SRE Agent can build and test a proposed
  fix in a sandbox before it opens the pull request; this module runs that sandbox in your own
  account, so the cost, the quotas and the isolation rules are yours. It creates a VPC with one
  public subnet for the NAT gateway and a private subnet per zone (outbound HTTPS only, no
  inbound), an ECS cluster, one Fargate task definition per runtime you give an image for, a task
  role with **no permissions** and an execution role, log groups, and a Lambda poller on an
  EventBridge schedule. The poller asks SRE Agent for work with an organization API key that
  carries the single scope `verifier:poll` (read from a Secrets Manager secret you create, so the
  key never enters state) and starts the image for the job it is handed. Nothing existing changes:
  the module only adds resources when you apply it. The poller's IAM is four statements, none on
  every resource: write its own logs, read the one secret, `ecs:RunTask` on the verifier task
  definitions in the one cluster, and `iam:PassRole` on the two task roles to ECS tasks only.
  The platform never connects to your account; the poller makes outbound HTTPS requests to your
  SRE Agent and calls ECS in your account. The tasks' network is yours: egress is TCP 443 to
  anywhere (Fargate's image pull and log delivery ignore a proxy, so it cannot be narrowed to
  one), and SRE Agent's per-repository network setting is not enforced on it.
- `verifier`: `poller_reserved_concurrency` (default `null`, no reservation: overlapping polls are
  safe, and a reservation fails to apply on an account whose Lambda concurrency is still the
  new-account 10), `alarm_actions` (two optional alarms on the same actions: the poller's
  `Errors`, and a metric filter on its `level=error` log lines, which also covers an image or
  poller SRE Agent refuses with `426`, a `RunTask` ECS refused and a job for a runtime with no task
  definition, none of which raise), `log_kms_key_arn` (a customer-managed key for both log groups),
  `ecr_repository_arns` (the execution role pulls from named private repositories only; it has no
  ECR permission by default) and validation of `availability_zones` (one to three),
  `api_key_secret_arn` (the full ARN with its suffix, in the deployment Region),
  `api_key_kms_key_arn` (a key ARN; the grant is limited to Secrets Manager and the one secret),
  `poll_schedule_expression` (`rate(1 minute)` to `rate(4 minutes)`, because SRE Agent treats a
  poller silent for 5 minutes as gone and 5 would sit on that bound), `log_retention_days` (a value CloudWatch offers) and
  `vpc_cidr` (/16 to /24). `no_proxy` defaults to `localhost,127.0.0.1,::1`. The execution role has
  an inline policy for its own log stream instead of the AWS managed policy, the two ECS roles
  trust ECS tasks of the account only, and the poller's timeout is 60 seconds. A failed poll is not
  retried by Lambda; the next scheduled poll is the retry. The poller re-reads a rotated API key
  without a redeploy, raises when the key stays refused, and never follows a redirect.

## [4.0.0]

### Removed (major: permissions were removed)
- `aws-readonly`: the `waf` and `apigateway` groups that `enable_waf_read` and
  `enable_apigateway_read` switched (`wafv2:ListWebACLs`, `wafv2:GetWebACL`,
  `wafv2:ListResourcesForWebACL`, `wafv2:GetLoggingConfiguration`,
  `wafv2:GetSampledRequests`, `wafv2:GetRateBasedStatementManagedKeys` and
  `apigateway:GET`) and the `NoApiKeyValues` deny that came with the API Gateway allow.
  SRE Agent removed the traffic protection preview that read them, and nothing in the
  product reads WAF or API Gateway any more. Nothing is granted that was not before.
- `aws-readonly`: the stale mentions of API Gateway in the `enable_networking` description
  and in the networking group's comment. `apigateway:GET` left that group in 3.0.0.

### Deprecated
- `aws-readonly`: `enable_waf_read` and `enable_apigateway_read` stay as no-op variables
  (default `false`) so an existing module call keeps planning. They grant nothing; setting
  one to `true` raises a warning from a `check` block. They will be removed in 5.0.

### Added
- `aws-readonly`: `tests/policy.tftest.hcl`, which pins that the rendered policy holds no
  `wafv2:` or `apigateway:` action and no `NoApiKeyValues` deny, and that the two
  deprecated variables change nothing.

### Upgrading from 3.x
- Nothing to change in your module call: plans keep working. Delete `enable_waf_read` and
  `enable_apigateway_read` from it at your leisure. A role that already holds the WAF and
  API Gateway actions loses them on apply, which the product no longer needs. A policy
  copied by hand can drop the `EdgeInventory`, `ApiGatewayRead`, `NoApiKeyValues` and
  `WafRead` statements; keeping them is harmless.

## [3.1.0]

### Added
- `aws-cleanup`: a new module, the role behind SRE Agent's AWS cleanup connector
  (`aws_cleanup`), which Self-healing's deletions go through. Five switches, all on by
  default, each granting only what that group of deletions needs: `enable_iam_deletions`
  (`iam:DeleteAccessKey`, `iam:DeleteLoginProfile` on the account's users, with the reads that
  prove them unused, and the reads of the customer-managed policies attached to a user or its
  groups, `iam:GetPolicy` and `iam:GetPolicyVersion`, that prove the user is not an
  administrator), `enable_ebs_deletions` (snapshot, delete and recreate an unattached volume; to
  recreate one encrypted with a customer-managed key it also allows `kms:Decrypt`,
  `kms:DescribeKey`, `kms:GenerateDataKeyWithoutPlaintext`, `kms:ReEncryptFrom`,
  `kms:ReEncryptTo` and `kms:CreateGrant` on the account's keys in `aws_region`, only when EC2
  makes the call (`kms:ViaService`) and, for a grant, only for an AWS resource
  (`kms:GrantIsForAWSResource`); a volume encrypted with a key in another account is restored by
  hand), `enable_address_release` (`ec2:ReleaseAddress`), `enable_snapshot_image_deletions`
  (`ec2:DeleteSnapshot`, `ec2:DeregisterImage`, the Recycle Bin restores and the reads of your
  Recycle Bin rules) and `enable_log_retention` (`logs:PutRetentionPolicy`,
  `logs:DeleteRetentionPolicy`). Writes are scoped to a resource type in the account and
  `aws_region`, never to one id, and `ec2:CreateTags` is allowed only while a snapshot or volume is
  created (`ec2:CreateAction`). A Deny at the end refuses every destructive write the role is
  granted on a resource tagged `sre-agent:protect` (any value). Nothing existing changes: the
  module only adds a role when you apply it, and deleting the role stops every deletion.
- `aws-iam-hygiene`: a Deny of `iam:UpdateAccessKey` for a user tagged `sre-agent:protect` (any
  value), behind `enable_key_changes` like the Allow, with a `protect_tag_key` input. It only
  matters once you tag a user; nothing is denied until you do.

## [3.0.0]

### Added
- `aws-readonly`: a `waf` group behind `enable_waf_read` (default `false`, opt-in):
  `wafv2:ListWebACLs`, `wafv2:GetWebACL`, `wafv2:ListResourcesForWebACL`,
  `wafv2:GetLoggingConfiguration`, `wafv2:GetSampledRequests` and
  `wafv2:GetRateBasedStatementManagedKeys`. Turn it on for WAF-based client rates in
  traffic protection (which edge stands in front of a service, and who is hammering
  it). Left off, detection still works from DNS, metrics and logs and the product
  says which inputs it did not read. Every action is a read.
- `aws-readonly`: an `apigateway` group behind `enable_apigateway_read` (default
  `false`, opt-in) holding `apigateway:GET`, with an explicit `NoApiKeyValues` deny
  of the API key resources (`/apikeys`, `/apikeys/*` and the keys of a usage plan).
  The deny exists only where the allow does.

### Upgrading from 2.x (major: a permission was removed)
- `aws-readonly` no longer grants `apigateway:GET` by default. To keep API Gateway
  reads set `enable_apigateway_read = true`; to keep (or start) WAF-based client
  rates set `enable_waf_read = true` (both are off by default).

### Changed
- **Behaviour change for `aws-readonly` users who relied on API Gateway reads.**
  `apigateway:GET` moved out of the `networking` group into the new opt-in
  `apigateway` group, because IAM names every API Gateway read GET and stage
  variables, where some teams keep secrets, are readable through it. If you use
  API Gateway reads (for example for traffic protection), set
  `enable_apigateway_read = true`; otherwise the role no longer holds them, and a
  policy copied by hand should drop the action or keep the deny.

## [2.4.0]

### Added
- `aws-iam-hygiene`: a new module, the role behind SRE Agent's AWS IAM hygiene
  connector (`aws_iam`). It grants `iam:GetUser`, `iam:ListAccessKeys` and
  `iam:GetAccessKeyLastUsed` to read who holds an access key and when it was
  last used, and `iam:UpdateAccessKey` (behind `enable_key_changes`, default
  `true`) to set a key Active or Inactive, all on `arn:aws:iam::<account>:user/*`.
  The Verify button's `iam:SimulatePrincipalPolicy`, scoped to the role's own
  ARN, is behind `enable_verification` as in the other modules. It never
  deletes or creates a key and touches no user, policy or login. Nothing
  existing changes: the module only adds a role when you apply it.

## [2.3.1]

### Fixed
- Documentation: the READMEs said EKS workloads need the `kubernetes-rbac`
  module. SRE Agent now discovers EKS clusters and their workloads from
  `aws-readonly` alone, through `eks:ListClusters` and `eks:DescribeCluster`
  (compute group) and Container Insights' metric dimensions via
  `cloudwatch:ListMetrics` (observability group), both already granted.
  `kubernetes-rbac` is still what reads the cluster's own API. No change to
  what either module grants.

## [2.3.0]

### Added
- `aws-readonly`: the compliance posture scan's reads. The `identity` group
  (`enable_identity_read`) gains `iam:GenerateCredentialReport` plus
  `sso:Describe*`, `sso:List*`, `identitystore:Describe*` and
  `identitystore:List*`; the `compute` group (`enable_compute`) gains
  `ec2:GetEbsEncryptionByDefault`. Together with reads the groups already
  carried (trails, log groups, RDS and volume describes), these are what the
  product's Compliance page computes account evidence from: root and password
  hygiene from the credential report (key ages and MFA facts, never secrets),
  who reaches the account through Identity Center, and whether new EBS volumes
  encrypt by default. Every addition is a read; the `Generate*` verbs only
  compute reports. Refuse any of it and the affected controls report no data
  and name the missing grant.

## [2.2.0]

### Added
- `aws-readonly`, `aws-ssm-remediation`: an optional `Verification` statement,
  `iam:SimulatePrincipalPolicy` scoped to the module's own role ARN, behind
  `enable_verification` (default `true`). It is what lets the product's Verify
  button (Settings &rarr; Infrastructure &rarr; "Required AWS permissions") ask
  IAM whether the role really allows what the app derived and answer with
  evidence instead of "unverified". Read-only, and it can simulate nothing but
  the role it rides on; a role built from these modules before this version can
  do everything except be verified, which is exactly the diagnostic the button
  shows.

### Fixed
- `aws-readonly` README: the toggle table still documented the per-service
  variables 2.0.0 replaced (`enable_ec2`, `enable_ecs`, ...), so a reader
  following it wrote variables `terraform plan` refuses. It now documents the
  real grouped toggles.

## [2.1.0]

### Added
- `aws-readonly`: ACM read joins the networking group —
  `acm:DescribeCertificate`, `acm:ListCertificates` and
  `acm:ListTagsForCertificate` — so the product can discover the account's
  certificates and watch their expiry before it takes an endpoint down.
  `acm:GetCertificate` and `acm:ExportCertificate` stay deliberately absent:
  Export returns the private key of an exportable certificate, which is data,
  not shape.

### Changed
- Releases now cut themselves: when a `feat:` or `fix:` commit reaches main
  with green CI, the release workflow computes the bump from the commit
  messages (`feat!`/`BREAKING` major, `feat` minor, `fix` patch) and refuses
  to release until this file carries a section for that version. Writing the
  changelog entry IS the release decision; the tagging is just mechanics.

## [2.0.1]

### Fixed
- The read-only example still passed `enable_xray`, removed in 2.0.0. The
  modules themselves were unaffected, but the example did not validate. Caught
  by CI, which is what it is for.

## [2.0.0]

### Changed (breaking)
- `aws-readonly` now takes **service-group** toggles instead of one per
  service. `enable_ec2`, `enable_ecs`, `enable_eks`, `enable_lambda`,
  `enable_autoscaling` and `enable_load_balancing` are replaced by
  `enable_compute` and `enable_networking`; `enable_cloudwatch`,
  `enable_logs`, `enable_cloudtrail` and `enable_xray` by
  `enable_observability`. At this breadth a per-service list was unreviewable.

### Added
- Much wider read coverage, so FinOps savings, capacity planning and incident
  correlation all have more to work with: S3 (configuration), EFS, FSx, Backup,
  DynamoDB, Redshift, MemoryDB, Kinesis, Firehose, SQS, SNS, MSK, EventBridge,
  Route 53, CloudFront, API Gateway, Direct Connect, Global Accelerator,
  Elastic Beanstalk, Batch, ECR, Step Functions, AWS Health and Service Quotas.
- A `cost` group: Cost Explorer, Budgets, Pricing, Savings Plans, Compute
  Optimizer and Cost Optimization Hub. This is the difference between
  estimating savings from a hard-coded price list and reporting what the
  account is actually billed.
- An `identity` group (IAM read), which turns a CloudTrail entry from "some
  principal" into "this role".
- A `governance` group: tagging, Resource Groups, Config, Organizations.

### Security
- The policy draws an explicit **control plane, not data plane** line, and it
  is verified rather than asserted: no `s3:GetObject`, `dynamodb:GetItem`,
  `kinesis:GetRecords`, `sqs:ReceiveMessage`, `secretsmanager:GetSecretValue`
  or `ssm:GetParameter`. This is deliberately narrower than AWS's own
  `ReadOnlyAccess`, which includes several of those.

## [1.0.0]

### Added
- `aws-readonly`: the role SRE Agent assumes to read an AWS account, covering
  EC2, CloudWatch, CloudWatch Logs, ECS, Lambda and CloudTrail by default, with
  X-Ray and Bedrock opt-in.
- `aws-ssm-remediation`: opt-in `ssm:SendCommand`, scoped by instance tag and
  SSM document, refusing an unscoped grant at plan time.
- `kubernetes-rbac`: ServiceAccount, read-only ClusterRole and binding, with
  optional metrics and events, plus a long-lived token for Kubernetes 1.24+.
