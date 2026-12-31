# Dev-only override of _common/wordpress.hcl.

# Skipped locally: no NFS server (k3s local-path instead) and no EKS add-ons.
dependency "efs" {
  config_path  = "../efs"
  skip_outputs = true
  enabled      = false
}

dependency "eks_addons" {
  config_path  = "../eks-addons"
  skip_outputs = true
  enabled      = false
}

inputs = {
  # No Secrets Store CSI driver: Terraform writes the Kubernetes Secret.
  use_secrets_store_csi_driver = false
  # No ALB or public DNS locally.
  expose_ingress_hostname = false
}
