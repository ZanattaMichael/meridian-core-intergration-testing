#!/usr/bin/env bash
# Prints the probe's report from a cloud VM, for Meridian's verify.endpoints:
#
#   scripts/vm-report.sh HOST USER
#
# Over SSH with the run's key ($E2E_SSH_KEY_FILE, else $RUNNER_TEMP/e2e_key),
# through scripts/ssh-proxy.sh on AWS and Google Cloud (E2E_CLOUD), directly
# on Azure (a public address open to the job only). The probe listens on the
# VM's loopback only, so it is asked from the VM itself.
set -euo pipefail
host="${1:?usage: vm-report.sh HOST USER}"
user="${2:?usage: vm-report.sh HOST USER}"
key="${E2E_SSH_KEY_FILE:-${RUNNER_TEMP:?}/e2e_key}"
here="$(cd "$(dirname "$0")" && pwd)"
opts=(-i "$key" -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=30)
if [ "${E2E_CLOUD:-}" != azure ]; then
  opts+=(-o "ProxyCommand=$here/ssh-proxy.sh %h %p")
fi
exec ssh "${opts[@]}" "$user@$host" /usr/local/bin/meridian-probe report --url http://127.0.0.1:8080 --wait 60
