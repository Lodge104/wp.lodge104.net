locals {
  env = "test"

  # CloudFront ALB origin read timeout (seconds); default 60.
  cloudfront_origin_read_timeout = 180

  # Environment-specific network and workload sizing.
  vpc_cidr = "10.20.0.0/16"

  eks_node_groups = {
    general = {
      min_size     = 2
      # The 4th node is room for the green pods during an image refresh.
      max_size     = 4
      desired_size = 2
      # Graviton -- matches the arm64 AMI default in _common/eks.hcl. See
      # issue #32.
      instance_types = ["t4g.medium"]
      capacity_type  = "ON_DEMAND"
      # Runs noon to midnight America/New_York; see the environment scheduler
      # runbook: https://docs.lodge104.net/infrastructure/lodge104-net/environment-scheduler
      tags = { Schedule = "daily:1200-2400" }
    }
  }

  rds_instances = {
    writer  = { instance_class = "db.serverless" }
    reader1 = { instance_class = "db.serverless" }
  }

  rds_scaling = {
    min_capacity = 0
    max_capacity = 16
  }

  # ElastiCache block removed -- WordPress now uses the in-cluster
  # Memcached sub-chart instead of the managed ElastiCache service. See
  # issue #32.

  wordpress = {
    blog_name        = "Lodge104 (Test)"
    replica_count    = 2
    resources_preset = "medium"
    # Matches the existing bound PVC. Kubernetes can't shrink a bound PVC, so
    # this can only go up. On EFS the size isn't enforced and doesn't affect cost.
    persistence_size         = "20Gi"
    pdb_create               = true
    pod_anti_affinity_preset = "hard"
    # Mondays 13:00 ET, while the nodes are scheduled on; two days ahead of prod.
    image_refresh_schedule = "0 13 * * 1"
  }
}
