# Dev-only override of _common/eks.hcl. k3s ships its own CoreDNS, CNI and
# kube-proxy, Floci publishes no add-on versions for current Kubernetes, and
# the caller (the account root) already is cluster admin.
inputs = {
  addons                                   = {}
  enable_cluster_creator_admin_permissions = false
}
