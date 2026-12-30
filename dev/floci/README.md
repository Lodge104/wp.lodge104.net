# dev on Floci

`dev` runs on your machine against [Floci](https://github.com/floci-io/floci),
a local AWS emulator. It uses no AWS account or credentials. `test` and `prod`
are unaffected.

## Use

Needs Docker, Terragrunt, Terraform, the AWS CLI, `kubectl` and `jq` (the dev
container has them), and port 80 and 4566 free.

```bash
dev/floci/floci.sh up     # start Floci and apply every dev stack (~4 min)
dev/floci/floci.sh apply  # after a Terragrunt change
dev/floci/floci.sh seed   # a few sample posts
dev/floci/floci.sh down   # remove everything, including the data
```

Open <http://dev.wp.lvh.me/wp-admin/>. `dev.wp.lvh.me` is a public DNS name
for 127.0.0.1 (WordPress multisite refuses `localhost`), so it needs DNS to
resolve. In Codespaces, open it from VS Code Desktop with port 80 forwarded to
local port 80; the browser editor's forwarded URL will not work.

Run anything else against the local AWS through `run`:

```bash
dev/floci/floci.sh run kubectl -n wordpress get pods
dev/floci/floci.sh run aws secretsmanager get-secret-value \
  --secret-id net-lodge104-wp-dev-wordpress-admin-credentials \
  --query SecretString --output text      # admin login
```

To run `terragrunt` on one stack, use
`dev/floci/floci.sh run bash -c 'cd dev/us-east-1/wordpress && terragrunt plan'`.

Floci keeps its state in memory: after it or the machine restarts, `up` removes
what is left and starts empty.

## Data

There is no promotion into `dev` from AWS. To use real content, export it from
`test`, **remove all user data first** (users, orders, comments, form entries,
API keys in options), then:

```bash
dev/floci/floci.sh seed sanitized.sql test.wp.lodge104.net
```

Only the database is imported, not uploads or plugins.

## How it is wired

| File | What it changes for dev |
|---|---|
| `../root.hcl` | Found before the repository's `root.hcl`: state, provider and dummy credentials point at Floci; fails if Floci is not running |
| `../env.hcl` | One node, one replica, local storage, HTTP, no `dev.cdn` alias, AWS CLI calls made while parsing go to Floci |
| `acm.hcl`, `route53-zone.hcl` | The zone is `dev/us-east-1/route53-dev`, without DNSSEC |
| `eks.hcl` | No managed add-ons or creator access entry |
| `wordpress.hcl` | No EFS, add-ons, Secrets Store CSI driver or ALB hostname |
| `skip.hcl` | Stacks not applied: `efs`, `eks-addons`, `amp`, `image-optimizer`, `route53`, `route53-private`, `route53-cdn-alias` |

## What dev does not test

- **Storage:** k3s `local-path` instead of EFS, so one WordPress replica.
- **Edge:** CloudFront, WAF and ACM resources are created but no traffic goes
  through them; no ALB, no TLS.
- **Database:** a `mysql:8.0` container, not Aurora.
- **Compute:** one k3s node; no spot, autoscaling or EKS add-ons; the host's
  CPU architecture.
- **Secrets and IAM:** Terraform writes the database password to a Kubernetes
  Secret; no Pod Identity or CSI driver; IAM is not enforced.
- **Plugins:** WP Offload Media, FluentSMTP and C3 are not set up or verified
  locally. The pods hold no real AWS credentials.

Check those in `test`.
