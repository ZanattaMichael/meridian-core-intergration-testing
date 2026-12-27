#!/usr/bin/env bash
# An SSH ProxyCommand that reaches a cloud VM by its private address, with no
# public IP, through the cloud's own identity-based tunnel:
#
#   AWS           EC2 Instance Connect Endpoint (aws ec2-instance-connect open-tunnel)
#   Google Cloud  IAP TCP forwarding (gcloud compute start-iap-tunnel)
#
#   ssh -o ProxyCommand='scripts/ssh-proxy.sh %h %p' user@10.60.1.12
#
# E2E_CLOUD says which cloud; the job's sign-in (cloud-login) is used.
set -euo pipefail
host="${1:?usage: ssh-proxy.sh HOST PORT}"
port="${2:-22}"
case "${E2E_CLOUD:?set E2E_CLOUD to aws or gcp}" in
  aws)
    id="$(aws ec2 describe-instances \
      --filters "Name=private-ip-address,Values=$host" "Name=instance-state-name,Values=running" \
      --query 'Reservations[0].Instances[0].InstanceId' --output text)"
    [ -n "$id" ] && [ "$id" != None ] || { echo "ssh-proxy: no running instance at $host" >&2; exit 1; }
    exec aws ec2-instance-connect open-tunnel --instance-id "$id" --remote-port "$port"
    ;;
  gcp)
    read -r name zone < <(gcloud compute instances list --project "$E2E_GCP_PROJECT" \
      --filter "networkInterfaces[0].networkIP=$host" --format 'value(name,zone.basename())')
    [ -n "${name:-}" ] || { echo "ssh-proxy: no instance at $host" >&2; exit 1; }
    exec gcloud compute start-iap-tunnel "$name" "$port" --listen-on-stdin \
      --zone "$zone" --project "$E2E_GCP_PROJECT" --verbosity warning
    ;;
  *) echo "ssh-proxy: no private route for $E2E_CLOUD" >&2; exit 1 ;;
esac
