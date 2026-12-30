# Dev-only override of _common/route53.hcl. Not applied locally (no public DNS),
# and there is no global/route53-dev to depend on.
exclude {
  if      = true
  actions = ["all"]
}

dependency "zone" {
  config_path  = "../route53-dev"
  skip_outputs = true
}
