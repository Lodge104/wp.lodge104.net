#!/usr/bin/env bash
# Blue/green image refresh. "Blue" is the Helm-managed Deployment, "green" a
# temporary copy that serves traffic while blue is upgraded.
# Env: NAMESPACE, APP (release, Deployment, Ingress and HPA name).
# FORCE=true switches even without a new image, to rehearse a refresh.
set -euo pipefail

GREEN="$APP-green"
ACTION="alb.ingress.kubernetes.io/actions.$APP-bg"
DRAIN_SECONDS="${DRAIN_SECONDS:-150}"
TIMEOUT="${TIMEOUT:-900s}"
HPA_MIN=""

k() { kubectl -n "$NAMESPACE" "$@"; }
log() { echo "$(date -u +%FT%TZ) $*"; }

green_weight() {
  k get ingress "$APP" -o json |
    jq -r --arg a "$ACTION" --arg s "$GREEN" \
      '.metadata.annotations[$a] | fromjson | .forwardConfig.targetGroups[] | select(.serviceName == $s) | .weight'
}

# $1 = blue weight, $2 = green weight
switch_traffic() {
  local action
  action=$(k get ingress "$APP" -o json | jq -c --arg a "$ACTION" --arg s "$GREEN" --argjson blue "$1" --argjson green "$2" \
    '.metadata.annotations[$a] | fromjson | .forwardConfig.targetGroups |= map(.weight = (if .serviceName == $s then $green else $blue end))')
  k annotate ingress "$APP" --overwrite "$ACTION=$action"
  log "traffic: blue=$1 green=$2; waiting ${DRAIN_SECONDS}s for connections to drain"
  # Backgrounded so that a TERM is handled right away.
  sleep "$DRAIN_SECONDS" &
  wait $!
}

# Image(s), by digest, the wordpress containers of the ready pods are running.
running_image() {
  k get pods -l "app.kubernetes.io/instance=$APP,app.kubernetes.io/name=$1" -o json |
    jq -r '[.items[] | select(.metadata.deletionTimestamp == null) | .status.containerStatuses[]?
            | select(.name == "wordpress" and .ready) | .imageID] | unique | join(" ")'
}

create_green() {
  k get deployment "$APP" -o json | jq --arg name "$GREEN" --arg app "$APP" --argjson replicas "$1" '
    {"app.kubernetes.io/name": $name, "app.kubernetes.io/instance": $app} as $labels
    | {apiVersion, kind, metadata: {name: $name, labels: $labels}, spec}
    | .spec.replicas = $replicas
    | .spec.selector = {matchLabels: $labels}
    | .spec.template.metadata.labels = $labels
    | del(.spec.strategy, .spec.template.spec.readinessGates)
    # Green may share nodes, so it does not need one node per pod.
    | .spec.template.spec.affinity = {podAntiAffinity: {preferredDuringSchedulingIgnoredDuringExecution: [
        {weight: 100, podAffinityTerm: {topologyKey: "kubernetes.io/hostname", labelSelector: {matchLabels: $labels}}}]}}
    | (.spec.template.spec | .containers, .initContainers // empty | .[] | select(.image | test("bitnami/wordpress[:@]")))
      |= (.image |= sub("@sha256:.*$"; "") + (if test(":[^/]*$") then "" else ":latest" end) | .imagePullPolicy = "Always")
  ' | k create -f -
}

# Point every wordpress-image container of blue at $1.
pin_blue() {
  local images
  images=$(k get deployment "$APP" -o json | jq -r --arg image "$1" \
    '.spec.template.spec | .containers, .initContainers // empty | .[] | select(.image | test("bitnami/wordpress[:@]")) | "\(.name)=\($image)"')
  # shellcheck disable=SC2086
  k set image "deployment/$APP" $images
}

restore_hpa() {
  if [[ -n "$HPA_MIN" ]]; then
    k patch hpa "$APP" --type=merge -p "{\"spec\":{\"minReplicas\":$HPA_MIN}}" || log "WARNING: restore HPA minReplicas=$HPA_MIN by hand"
  fi
}

cleanup() {
  local status=$?
  restore_hpa
  # Never delete green while it may be serving.
  if [[ "$(green_weight)" == "0" ]]; then
    k delete deployment "$GREEN" --ignore-not-found
  else
    log "traffic is still on green; leaving it running. The next run resumes."
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 143' TERM

replicas=$(k get deployment "$APP" -o jsonpath='{.spec.replicas}')
weight=$(green_weight)

if [[ "$weight" == "0" ]]; then
  k delete deployment "$GREEN" --ignore-not-found --wait
  create_green "$replicas"
  k rollout status "deployment/$GREEN" --timeout="$TIMEOUT"
  image=$(running_image "$GREEN")
  [[ -n "$image" && "$image" != *" "* ]] || { log "expected one image across ready green pods, got: ${image:-none}"; exit 1; }
  if [[ "${FORCE:-}" != true && "$image" == "$(running_image "$APP")" ]]; then
    log "already on the latest image; nothing to do"
    exit 0
  fi
  switch_traffic 0 100
else
  log "resuming: traffic is already on green"
  k rollout status "deployment/$GREEN" --timeout="$TIMEOUT"
  image=$(running_image "$GREEN")
  [[ -n "$image" && "$image" != *" "* ]] || { log "expected one image across ready green pods, got: ${image:-none}"; exit 1; }
fi

# Keep the HPA from shrinking blue while it is idle.
HPA_MIN=$(k get hpa "$APP" --ignore-not-found -o jsonpath='{.spec.minReplicas}')
if [[ -n "$HPA_MIN" ]] && ((replicas > HPA_MIN)); then
  k patch hpa "$APP" --type=merge -p "{\"spec\":{\"minReplicas\":$replicas}}"
fi

pin_blue "$image"
k rollout status "deployment/$APP" --timeout="$TIMEOUT"
switch_traffic 100 0
log "refresh complete: $image"
