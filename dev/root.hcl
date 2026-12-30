# -----------------------------------------------------------------------------
# Root configuration for dev ONLY. The dev shims' find_in_parent_folders
# ("root.hcl") finds this file before the repository's root.hcl, so dev runs
# on Floci (local AWS emulator, dev/floci/README.md): state, provider and
# credentials all point at it. test, prod and global are not affected.
# -----------------------------------------------------------------------------

locals {
  project_name = read_terragrunt_config("${get_repo_root()}/project.hcl").locals.project_name
  endpoint     = "http://localhost:4566"
}

remote_state {
  backend = "s3"
  config = {
    bucket       = "${local.project_name}-terraform-state"
    key          = "dev/${path_relative_to_include()}/terraform.tfstate"
    region       = "us-east-1"
    use_lockfile = true

    endpoints                   = { s3 = local.endpoint, sts = local.endpoint }
    access_key                  = "test"
    secret_key                  = "test"
    use_path_style              = true
    skip_credentials_validation = true
    skip_metadata_api_check     = true
    skip_requesting_account_id  = true
  }
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite_terragrunt"
  }
}

terraform {
  # Applies to Terraform and everything it starts (the `aws eks get-token`
  # exec plugin, local-exec scripts), whatever the shell has configured.
  extra_arguments "floci" {
    commands = ["init", "validate", "plan", "apply", "destroy", "import", "refresh", "output", "state", "console"]
    env_vars = {
      AWS_ENDPOINT_URL            = local.endpoint
      AWS_ACCESS_KEY_ID           = get_env("FLOCI_ACCESS_KEY_ID", "test")
      AWS_SECRET_ACCESS_KEY       = get_env("FLOCI_SECRET_ACCESS_KEY", "test")
      AWS_SESSION_TOKEN           = ""
      AWS_CONFIG_FILE             = "/dev/null"
      AWS_SHARED_CREDENTIALS_FILE = "/dev/null"
      AWS_REGION                  = "us-east-1"
      AWS_DEFAULT_REGION          = "us-east-1"
    }
  }

  before_hook "require_floci" {
    commands = ["init", "plan", "apply", "destroy", "import", "refresh"]
    execute  = ["curl", "-fsS", "-o", "/dev/null", "${local.endpoint}/_floci/health"]
  }
}

generate "provider" {
  path      = "provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<-EOF
    terraform {
      required_version = ">= 1.9.0"
    }

    provider "aws" {
      region                      = "us-east-1"
      access_key                  = "test"
      secret_key                  = "test"
      skip_credentials_validation = true
      skip_metadata_api_check     = true
      s3_use_path_style           = true
    }
  EOF
}
