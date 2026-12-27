#!/usr/bin/env bash
# Runs in the background during a kubernetes lab: saves the logs of every pod
# in the suite's namespaces (mer-*) to DIR before destroy removes them, so a
# failed probe check can still be read afterwards.
#   scripts/collect-k8s-logs.sh DIR &
set -uo pipefail
dir="${1:?usage: collect-k8s-logs.sh DIR}"
mkdir -p "$dir"
while true; do
  for ns in $(kubectl get ns -o name 2>/dev/null | sed -n 's|^namespace/\(mer-.*\)|\1|p'); do
    for pod in $(kubectl get pods -n "$ns" -o name 2>/dev/null); do
      out="$dir/$ns-${pod#pod/}.log"
      kubectl logs -n "$ns" "$pod" --all-containers --prefix >"$out.tmp" 2>/dev/null && mv "$out.tmp" "$out"
    done
    kubectl get events -n "$ns" --sort-by=.lastTimestamp >"$dir/$ns-events.txt" 2>/dev/null
  done
  sleep 5
done
