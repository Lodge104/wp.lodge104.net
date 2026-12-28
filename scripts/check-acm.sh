#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# Checks that every env's ACM certificate is ECDSA P-384 (#98): each acm stack
# renders _modules/acm with key_algorithm = EC_secp384r1, and nothing else in
# the repo creates certificates. Offline; needs terragrunt and jq.
#
# Usage: scripts/check-acm.sh
# -----------------------------------------------------------------------------
set -euo pipefail

repo_root="$(git rev-parse --show-toplevel)"
cd "$repo_root"

out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

fail=0
stacks=(*/*/acm)
scripts/render-snapshot.sh "$out" "${stacks[@]}" >/dev/null

for stack in "${stacks[@]}"; do
  if jq -e '.inputs.key_algorithm == "EC_secp384r1" and (.terraform.source | endswith("/_modules/acm"))' \
    "${out}/${stack//\//_}.json" >/dev/null; then
    echo "ok   ${stack}"
  else
    echo "FAIL ${stack}: expected _modules/acm with key_algorithm EC_secp384r1"
    fail=1
  fi
done

if grep -rnE 'terraform-aws-modules/acm|resource "aws_acm_certificate"' \
  --include='*.hcl' --include='*.tf' --exclude-dir='.terra*' _common _modules dev test prod global |
  grep -v '^_modules/acm/'; then
  echo "FAIL: certificates must be created by _modules/acm"
  fail=1
fi

exit "$fail"
