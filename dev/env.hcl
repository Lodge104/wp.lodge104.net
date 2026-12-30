locals {
  env = "dev"

  # dev runs on Floci, which has no apex zone to hold dev.cdn.<domain>.
  cdn_apex_alias = false

  # AWS CLI calls made while Terragrunt parses (run_cmd) go to Floci too.
  aws_cli = [
    "env", "-u", "AWS_PROFILE", "-u", "AWS_SESSION_TOKEN",
    "AWS_ENDPOINT_URL=http://localhost:4566", "AWS_ACCESS_KEY_ID=test", "AWS_SECRET_ACCESS_KEY=test",
    "AWS_REGION=us-east-1", "aws",
  ]

  # Environment-specific network and workload sizing.
  vpc_cidr = "10.10.0.0/16"

  # Floci runs one k3s node per cluster; sizes and instance type are metadata.
  eks_node_groups = {
    general = {
      min_size       = 1
      max_size       = 1
      desired_size   = 1
      instance_types = ["t4g.large"]
      capacity_type  = "ON_DEMAND"
      # Floci publishes no AMI release parameter for current Kubernetes versions.
      use_latest_ami_release_version = false
    }
  }

  # No Cluster Autoscaler ASG discovery tags on dev's node groups.
  eks_cluster_autoscaler_tags = false

  rds_instances = {
    writer = { instance_class = "db.serverless" }
  }

  rds_scaling = {
    min_capacity             = 0
    max_capacity             = 4
    seconds_until_auto_pause = 300
  }

  # Dev has no destroy-time final-snapshot hook (skip_final_snapshot only).
  rds_destroy_snapshot_hook = false

  # Dev's uploads CDN uses the module's default OAC name ("cdn") rather than
  # "cdn-dev". Renaming would replace the OAC.
  cdn_origin_access_control_name = null

  # ElastiCache block removed -- WordPress now uses the in-cluster
  # Memcached sub-chart instead of the managed ElastiCache service. See
  # issue #32.

  wordpress = {
    blog_name                = "Lodge104 (Dev)"
    replica_count            = 1 # one k3s node
    resources_preset         = "small"
    persistence_size         = "5Gi"
    pdb_create               = false
    pod_anti_affinity_preset = "soft"

    wellknown_hook                       = false
    hpa_enabled                          = false
    resource_limits                      = false
    www_redirect                         = false
    root_domain_ingress_hosts            = false
    skip_install                         = null
    helm_timeout                         = 900
    admin_secret_recovery_window_in_days = 0

    # Local-only chart values, applied last.
    extra_values = [<<-EOT
      wordpressScheme: http
      wordpressHost: dev.wp.lvh.me
      multisite:
        host: dev.wp.lvh.me
      service:
        type: LoadBalancer
        ports:
          http: 80
      ingress:
        enabled: false
      persistence:
        storageClass: local-path
        accessModes:
          - ReadWriteOnce
      # No Secrets Store CSI driver locally (see dev/floci/wordpress.hcl).
      extraVolumes:
        - name: apache-remoteip-conf
          configMap:
            name: wordpress-remoteip-config
      extraVolumeMounts:
        - name: apache-remoteip-conf
          mountPath: /opt/bitnami/apache/conf/deflate.conf
          subPath: deflate.conf
          readOnly: true
    EOT
    ]
  }
}
