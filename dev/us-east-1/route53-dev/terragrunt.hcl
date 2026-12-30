# dev's zone lives in Floci, not global/route53-dev.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path = "${get_repo_root()}/_common/route53-zone.hcl"
}

include "floci" {
  path = "${get_repo_root()}/dev/floci/route53-zone.hcl"
}
