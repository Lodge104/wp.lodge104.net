# Thin shim – source, dependencies and inputs live in _common/cloudfront-waf.hcl.
include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path = "${get_repo_root()}/_common/cloudfront-waf.hcl"
}

inputs = {
  # Lets the Divi MCP client save large layouts on test.
  allow_divi_mcp_large_bodies = true
}
