# Thin shim – source, dependencies and inputs live in _common/route53-private.hcl.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path = "${get_repo_root()}/_common/route53-private.hcl"
}

# A private zone at the env domain hides the public zone inside the VPC, so
# WordPress couldn't resolve its own hostname (WP-Cron, auto-updates). A
# private zone apex can't alias CloudFront, so use a subdomain instead.
inputs = {
  name = "internal.test.wp.lodge104.net"
}
