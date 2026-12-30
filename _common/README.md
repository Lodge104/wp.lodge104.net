# `_common/` – shared Terragrunt configuration

Every stack under `dev/`, `test/`, `prod/` and `global/` is a **thin shim**.
All logic lives here, so a routine change means editing **one file** in this
folder, and that change applies to every env at once.

```hcl
# <env>/<region>/<stack>/terragrunt.hcl  (or global/<stack>/terragrunt.hcl)
include "root" {
  path = find_in_parent_folders("root.hcl")     # remote state + provider
}

include "common" {
  path = "${get_repo_root()}/_common/<stack>.hcl" # source, deps, inputs
}

inputs = {}                                      # real one-off overrides only
```

## Layout

| Path | What it is |
|---|---|
| `../root.hcl` | Remote state (S3 key = stack path) and the generated `aws` provider. |
| `../project.hcl` | Project constants: `project_name`, `domain`, `parent_zone_id`. |
| `../<env>/env.hcl` | **Env-level knobs** (sizing, flags). Only values that differ from the `_common` defaults. |
| `../<env>/<region>/region.hcl` | `aws_region`, `alb_hosted_zone_id`. |
| `_env.hcl` | Helper that resolves the current stack's env/region/project context (see below). |
| `<stack>.hcl` | Full fragment for one stack: `terraform { source }`, `dependency` blocks with mocks, `locals`, `inputs`. |
| `route53-zone.hcl` | Shared by `global/route53-{dev,test,prod,wp}`; the zone name comes from the folder name. |
| `shared/*.hcl` | Plain `locals` that **other** stacks need to read (see "Shared values"). |
| `wordpress/` | Helm values for the WordPress release (`base.yaml` + `*.yaml.tpl` templates). |
| `mock-ca.pem` | Public self-signed dummy CA (`CN=mock`, no private key) used in EKS dependency mocks. Explicitly un-ignored in `.gitignore`. |

`dev` runs on the Floci emulator. Its overrides live under `dev/` (`dev/root.hcl`
and a second `include "floci"` in some shims, see
[`dev/floci/README.md`](../dev/floci/README.md)). `_common/` only has neutral
knobs for it: `cdn_apex_alias`, `aws_cli` and `wordpress.extra_values`.

## How to change X

| I want to… | Edit |
|---|---|
| Change a value for **one env** (sizing, a flag) | `<env>/env.hcl` – see the knob list below. |
| Change a default / module input for **all envs** | `_common/<stack>.hcl` |
| Bump a module version | `terraform { source }` in `_common/<stack>.hcl` |
| Add/change a dependency or its mock outputs | `dependency` blocks in `_common/<stack>.hcl` |
| Change the Kubernetes version (EKS + bastion kubectl) | `_common/shared/eks.hcl` |
| Change the DB name / master user | `_common/shared/rds.hcl` (also hard-coded in `_modules/env-promotion/files/ssm-promote.sh`) |
| Change the WordPress chart version / release name | `_common/shared/wordpress.hcl` |
| Change WordPress Helm values for all envs | `_common/wordpress/base.yaml` |
| Change per-env WordPress Helm values | `_common/wordpress/env-values.yaml.tpl` (+ a knob in `env.hcl`) |
| Change ALB ingress annotations / hosts | `_common/wordpress/ingress.yaml.tpl` |
| Change the CloudFront cache behaviours | `_common/cloudfront.hcl` (`locals`) |
| Change image compression settings / what triggers it | `_common/image-optimizer.hcl` and `_modules/image-optimizer` (see its README) |
| Change remote state / the provider block | `../root.hcl` |
| Add a one-off override for a single stack | `inputs = { … }` in that stack's shim (shallow-merged over the fragment's inputs) |
| Add a new stack | `scripts/new-stack.sh <stack> <module-source> [env …]` |

## Env-level knobs (`<env>/env.hcl`)

Required in every env: `env`, `vpc_cidr`, `eks_node_groups`, `rds_instances`,
`rds_scaling`, and a `wordpress = { … }` map with `blog_name`,
`replica_count`, `resources_preset`, `persistence_size`, `pdb_create` and
`pod_anti_affinity_preset`.

Optional (default in brackets):

| Knob | Used by | Default |
|---|---|---|
| `is_prod` | everything via `_env.hcl` | `env == "prod"` |
| `serves_root_domain` | acm, cdn, cloudfront, wordpress – apex `<domain>`, `www.`, `store.`, `cdn.` | `false` |
| `acm_legacy_certificate` | acm – `"retain"` / `"serve"` the pre-P-384 certificate (see "ACM certificates") | unset |
| `eks_node_groups.<name>.az_index` | eks (pins the group to one public subnet/AZ) | unset (all AZs) |
| `eks_cluster_autoscaler_tags` | eks (ASG discovery tags) and eks-addons (installs Cluster Autoscaler when `true`) | `true` |
| `rds_deletion_protection` | rds | `is_prod` |
| `rds_final_snapshot` | rds | `is_prod` |
| `rds_backup_retention_period` | rds | `30` in prod, `7` otherwise |
| `rds_destroy_snapshot_hook` | rds – destroy-time `extra_arguments` | `true` |
| `cdn_force_destroy` | cdn | `!is_prod` |
| `cdn_origin_access_control_name` | cdn – `null` = module default `"cdn"` | `"cdn-<env>"` |
| `image_optimizer_png_quantize` | image-optimizer – 256-colour PNG palette (lossy) | `true` |
| `image_optimizer_jpeg_quality` | image-optimizer – JPEG quality | `82` |
| `image_optimizer_max_dimension` | image-optimizer – downscale longest side (px) | `2560` |
| `cloudfront_origin_read_timeout` | cloudfront | `60` |
| `cloudfront_access_logs` | cloudfront – needs a `cloudfront-logs` stack in that env | `false` |
| `wordpress.hpa_enabled` | wordpress | `true` |
| `wordpress.hpa_max_replicas` | wordpress | `10` in prod, `2` otherwise |
| `wordpress.pdb_min_available` | wordpress | `1` |
| `wordpress.resource_limits` | wordpress – explicit requests/limits | `true` |
| `wordpress.skip_install` | wordpress – `wordpressSkipInstall`; `null` omits it | `is_prod` |
| `wordpress.www_redirect` | wordpress – `www.<domain>` → `<domain>` 301 | `true` |
| `wordpress.root_domain_ingress_hosts` | wordpress – apex hosts on the ingress | `true` |
| `wordpress.wellknown_hook` | wordpress – `.well-known` postStart hook | `true` |
| `wordpress.helm_timeout` | wordpress – `null` = module default | `900` |
| `wordpress.admin_secret_recovery_window_in_days` | wordpress – `null` = module default (0) | `7` |

Inside a fragment, read optional knobs with a default so `env.hcl` only lists
real differences:

```hcl
locals {
  ctx     = read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals
  timeout = try(local.ctx.env_vars.cloudfront_origin_read_timeout, 60)
}
```

## ACM certificates

Every certificate managed here is ECDSA P-384 (`EC_secp384r1`), issued by
`_modules/acm` (one per env, `us-east-1`). The module rejects other algorithms
and `scripts/check-acm.sh` checks every env. Clients without P-384 support
cannot connect.

The consumers of `acm_certificate_arn` are the `cloudfront`, `cdn` and
`wordpress` (ALB ingress) stacks. Each has its own state, so the certificate is
swapped in stages.

### Migrating from RSA (#98)

`test` and `prod` have completed all the steps below, including retiring the
RSA certificate, and `dev` never had one. No env should set
`acm_legacy_certificate`: setting it now would create a new RSA certificate. The
steps apply only to an env whose state still holds an RSA certificate. For such
an env, set `acm_legacy_certificate = "retain"` in its `env.hcl` before step 2.

1. **Record** the current ARN and every association:
   `aws acm describe-certificate --region us-east-1 --certificate-arn <arn>
   --query 'Certificate.InUseBy'`. Stop if anything other than the env's two
   distributions and its WordPress ALB is listed.
2. **Issue:** plan and apply `<env>/us-east-1/acm`. Expect the old
   certificate to *move* to `legacy[0]`, one new `p384` certificate and its
   validation, and removal of the old validation *waiter* (nothing is deleted in
   AWS). **Stop if any `aws_route53_record` or `aws_acm_certificate` is
   destroyed or replaced.**
3. **Cut over:** plan and apply `cloudfront`, `cdn`, then `wordpress`. The only
   certificate change should be the ARN; review any other change separately.
4. **Verify:**
   - `KeyAlgorithm` is `EC-secp384r1` and the SANs match the old certificate.
   - Both distributions report `Deployed` with the new ARN, and the ALB 443
     listener uses it.
   - `openssl s_client -connect <host>:443 -servername <host> </dev/null |
     openssl x509 -noout -text | grep secp384r1` for a site and a `cdn.` host.
   - An uncached page (e.g. `/wp-login.php`) and a media file load. A 502 on the
     page means the CloudFront-to-ALB handshake failed.
   - The validation CNAMEs still resolve.
5. **Retire** (separate change, once `InUseBy` of the old certificate is empty):
   remove `acm_legacy_certificate` from `env.hcl` and apply `acm`. The plan must
   destroy only `aws_acm_certificate.legacy[0]`.

**Rollback** (until step 5): set `acm_legacy_certificate = "serve"`, apply
`acm`, then `cloudfront`, `cdn` and `wordpress`. The P-384 certificate stays
issued; set `"retain"` to try again.

All envs are now retired, so a follow-up can delete the `legacy` resource,
`moved` block, `legacy_certificate` variable and output, and this subsection.

### Validation records

The env's `acm` state owns its validation CNAMEs; don't declare them elsewhere
or delete them. ACM reuses one CNAME per domain per account, so records also
serve renewal of certificates outside this repo: the apex `<domain>` record
(owned by `prod/us-east-1/acm`) validates the `*.<domain>` certificate too.
Destroying the prod stack would break that certificate's renewal.

## `_env.hcl` exports

`read_terragrunt_config("${get_repo_root()}/_common/_env.hcl").locals` returns:

| Local | Example (dev) |
|---|---|
| `env` | `dev` (`global` for `global/` stacks) |
| `region` | `us-east-1` |
| `project` / `domain` | `net-lodge104-wp` / `lodge104.net` |
| `name` | `net-lodge104-wp-dev` – canonical resource-name prefix |
| `env_domain` | `dev.wp.lodge104.net` (`null` in `global/`) |
| `is_prod`, `serves_root_domain` | flags, see knobs above |
| `parent_zone_id`, `alb_hosted_zone_id` | from `project.hcl` / `region.hcl` |
| `env_vars`, `region_vars`, `project_vars` | raw `locals` of `env.hcl` / `region.hcl` / `project.hcl` |
| `stack_name`, `stack_path`, `is_global` | e.g. `vpc`, `dev/us-east-1/vpc`, `false` |
| `mock_outputs_allowed_terraform_commands` | `["init", "validate", "plan", "destroy"]` |

## Gotchas (Terragrunt v1.1.6)

- **Use `include` for fragments, `read_terragrunt_config` for helpers.** In a
  file loaded with `read_terragrunt_config()`, `find_in_parent_folders()` and
  `get_terragrunt_dir()` resolve from `_common/`, not from the stack. That's
  why `_env.hcl` walks up from `get_original_terragrunt_dir()`.
  `scripts/verify-env-helper.sh` checks this.
- **`include` is single-level.** A fragment can't `include` another file;
  read helpers with `read_terragrunt_config()` instead.
- **Fragments with `dependency` blocks can't be read from another stack.**
  `read_terragrunt_config()` tries to resolve the dependencies relative to
  the reader and fails. Put values other stacks need in `shared/<x>.hcl`.
- **`locals` are evaluated before dependencies.** Anything that uses
  `dependency.*.outputs` has to be written in `inputs` (or `generate`), not
  in `locals`.
- **Relative `config_path` resolves from the stack.** `config_path = "../vpc"`
  in a fragment points at the sibling stack of whichever env includes it.
- **No `dynamic` blocks inside `terraform {}`.** To switch an
  `extra_arguments` block off, set `commands = []` (see `rds.hcl`).
- **`null` inputs are passed through explicitly.** To fall back to a module
  default, leave the key out with a conditional `merge()` instead of setting
  it to `null` (see `cdn.hcl`, `wordpress.hcl`).
- **Optional dependencies:** `dependency { enabled = false }` keeps the
  dependency out of the run graph and resolves to its mocks (see the `logs`
  dependency in `cloudfront.hcl`).
- **Helm `values` lists are merged like repeated `-f` files.** For any
  top-level key, the last block that sets it wins wholesale; lists aren't
  concatenated. Keep every entry for a key (e.g. `extraVolumes`) in the same
  template.
- **`_modules/env-promotion/files/ssm-promote.sh` is embedded in a deployed
  SSM document.** Any edit to it, comments included, changes that resource
  on the next apply.
- **`image-optimizer` builds its package at plan/apply time.** A
  `before_hook` runs `scripts/build-image-optimizer.sh` (needs `python3`, `pip`
  and PyPI access) to populate `_modules/image-optimizer/build/`. It also
  owns the CDN bucket's single S3 notification configuration, so check for an
  existing one before applying to a new bucket.
- **Cluster Autoscaler version tracks Kubernetes.** The chart is pinned in
  `eks-addons.hcl` (9.60.1 = autoscaler 1.37.0 for Kubernetes 1.37); re-pin it
  when `kubernetes_version` changes. Node group `desired_size` is ignored by
  the EKS module, so the autoscaler (not Terraform) owns the live node count.

## Checking a change is a no-op

```bash
scripts/render-snapshot.sh /tmp/before        # on the base branch
# ...make the change...
scripts/render-snapshot.sh /tmp/after
diff -r /tmp/before /tmp/after                 # empty diff == same config
scripts/lint-shims.sh                          # shims stay thin
terragrunt hcl fmt --check
```

`render-snapshot.sh` renders every stack offline (dependency outputs are not
fetched, so no AWS access is needed) and masks render-time timestamps. Finish
with a read-only `terragrunt plan -lock=false` on the affected test/prod
stacks.
