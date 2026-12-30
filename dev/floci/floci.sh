#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Runs the dev environment on Floci (local AWS emulator). No AWS account or
# credentials are used. See README.md next to this file.
#
# Usage: dev/floci/floci.sh <command>
#   up     start Floci and apply every dev stack
#   seed   sample content, or: seed <sanitized.sql> <host in the dump>
#   apply  terragrunt run --all apply in dev/
#   run    run a command (aws, kubectl, terragrunt) against the local AWS
#   down   remove Floci and everything it created (all dev data is lost)
# -----------------------------------------------------------------------------
set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"
compose=(docker compose -f dev/floci/compose.yaml)

# Whatever the shell has configured, nothing here may reach real AWS. This also
# covers the run_cmd AWS CLI calls Terragrunt makes while parsing.
unset AWS_PROFILE AWS_SESSION_TOKEN AWS_SECURITY_TOKEN
export AWS_ENDPOINT_URL=http://localhost:4566
export AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1 AWS_REGION=us-east-1
export AWS_CONFIG_FILE=/dev/null AWS_SHARED_CREDENTIALS_FILE=/dev/null
# Separate cache: never reuse a working directory initialised against real AWS.
export TG_DOWNLOAD_DIR=/tmp/terragrunt-cache-floci
export KUBECONFIG="$repo_root/dev/floci/.kubeconfig"
credentials=dev/floci/.credentials

# EKS refuses the public test/test pair, so use a key Floci issued.
use_key() {
  [[ -f $credentials ]] || return 0
  # shellcheck source=/dev/null
  source "$credentials"
  export AWS_ACCESS_KEY_ID="$FLOCI_ACCESS_KEY_ID" AWS_SECRET_ACCESS_KEY="$FLOCI_SECRET_ACCESS_KEY"
}

create_key() {
  aws iam get-user --user-name dev-admin >/dev/null 2>&1 && return
  aws iam create-user --user-name dev-admin >/dev/null
  (umask 077 && aws iam create-access-key --user-name dev-admin \
    --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text |
    awk '{print "export FLOCI_ACCESS_KEY_ID=" $1 " FLOCI_SECRET_ACCESS_KEY=" $2}' >"$credentials")
}

healthy() { curl -fs "$AWS_ENDPOINT_URL/_floci/health" >/dev/null 2>&1; }

down() {
  # Floci's sibling containers, volumes and networks carry the label floci=true.
  mapfile -t ids < <(docker ps -aq --filter label=floci=true)
  ((${#ids[@]})) && docker rm -fv "${ids[@]}" >/dev/null
  "${compose[@]}" down
  # The EKS data volume has no label. Left behind, the next cluster boots on
  # the old node's state and k3s exits.
  mapfile -t vols < <({
    docker volume ls -q --filter label=floci=true
    docker volume ls -q --filter name=floci-aws-eks-net-lodge104-wp-dev
  } | sort -u)
  ((${#vols[@]})) && docker volume rm "${vols[@]}" >/dev/null
  mapfile -t nets < <(docker network ls -q --filter label=floci=true)
  ((${#nets[@]})) && docker network rm "${nets[@]}" >/dev/null
  rm -f "$credentials" "$KUBECONFIG"
  rm -rf "$TG_DOWNLOAD_DIR"
  find dev -name .terraform.lock.hcl -delete
}

wp() {
  kubectl -n wordpress exec -i deploy/wordpress -c wordpress -- wp "$@"
}

seed() {
  local dump="${1:-}" from="${2:-}" host=dev.wp.lvh.me
  if [[ -z $dump ]]; then
    for n in 1 2 3; do
      wp post create --url="http://$host" --post_status=publish \
        --post_title="Sample post $n" --post_content="Local sample content."
    done
    return
  fi
  [[ -f $dump && -n $from ]] || { echo "usage: $0 seed <sanitized.sql> <host in the dump>" >&2; exit 2; }
  wp db import - <"$dump"
  # The network tables still name the old host, so wp-cli must boot as it.
  wp search-replace "https://$from" "http://$host" --all-tables --url="$from" --skip-plugins --skip-themes
  wp search-replace "$from" "$host" --all-tables --url="$from" --skip-plugins --skip-themes
  wp cache flush --url="$host"
}

start() {
  # State is in memory: anything left from a stopped Floci is unusable.
  healthy || down
  "${compose[@]}" up -d
  for _ in $(seq 1 60); do
    healthy && return
    sleep 2
  done
  echo "Floci did not become healthy" >&2
  exit 1
}

apply() {
  (cd dev && terragrunt run --all --non-interactive --backend-bootstrap -- apply)
  aws eks update-kubeconfig --name net-lodge104-wp-dev >/dev/null
}

case "${1:-}" in
  up)
    start
    create_key
    use_key
    apply
    echo "WordPress: http://dev.wp.lvh.me/wp-admin/"
    ;;
  apply)
    use_key
    apply
    ;;
  seed)
    use_key
    shift
    seed "$@"
    ;;
  run)
    use_key
    shift
    "$@"
    ;;
  down) down ;;
  *)
    sed -n '3,13p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
