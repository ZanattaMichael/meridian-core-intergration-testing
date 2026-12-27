#!/usr/bin/env bash
# Boots a seed that `meridian apply` wrote for a cloud-init document on a real
# Ubuntu cloud image, in QEMU (KVM where the runner has it), and waits for the
# first boot to finish. Fails unless cloud-init reports no error and the
# probe's check passed on the machine.
#
#   scripts/boot-cloud-init.sh SEED_DIR PROBE_BINARY SSH_PRIVATE_KEY
#
# The VM reaches the runner only at QEMU's host address (10.0.2.2), where the
# probe binary is served; SSH is forwarded to 127.0.0.1:2222.
set -euo pipefail
seed="${1:?usage: boot-cloud-init.sh SEED_DIR PROBE_BINARY SSH_PRIVATE_KEY}"
binary="${2:?probe binary}"
key="${3:?ssh private key}"
work="${RUNNER_TEMP:-/tmp}/cloud-init-boot"
image="${E2E_CLOUD_IMAGE:-https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img}"
mkdir -p "$work/www"

[ -f "$work/base.img" ] || curl -fsSL --retry 3 -o "$work/base.img" "$image"
cloud-localds "$work/seed.iso" "$seed/user-data" "$seed/meta-data"
cp "$binary" "$work/www/meridian-probe"

python3 -m http.server 8099 --bind 127.0.0.1 --directory "$work/www" >"$work/http.log" 2>&1 &
http=$!
accel=(-machine accel=tcg)
[ -w /dev/kvm ] && accel=(-enable-kvm -cpu host)
qemu-system-x86_64 "${accel[@]}" -m 2048 -smp 2 -display none -snapshot \
  -drive "file=$work/base.img,if=virtio,format=qcow2" \
  -drive "file=$work/seed.iso,if=virtio,format=raw,media=cdrom" \
  -netdev user,id=net0,hostfwd=tcp:127.0.0.1:2222-:22 -device virtio-net-pci,netdev=net0 \
  -serial "file:$work/console.log" &
vm=$!
cleanup() { kill "$vm" "$http" 2>/dev/null || true; }
trap cleanup EXIT

ssh_vm() {
  ssh -p 2222 -i "$key" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=5 -o BatchMode=yes -o LogLevel=ERROR e2e@127.0.0.1 "$@"
}

for _ in $(seq 1 120); do
  ssh_vm true 2>/dev/null && break
  kill -0 "$vm" 2>/dev/null || { echo "::error::QEMU stopped"; tail -50 "$work/console.log"; exit 1; }
  sleep 5
done
ssh_vm true || { echo "::error::the VM never answered on SSH"; tail -80 "$work/console.log"; exit 1; }

status=0
ssh_vm cloud-init status --wait --long || status=$?
if [ "$status" -ne 0 ]; then
  echo "::error::cloud-init reported an error (exit $status)"
  ssh_vm sudo tail -60 /var/log/cloud-init-output.log || true
  exit 1
fi
ssh_vm sudo test -f /var/lib/meridian-probe/.checked
ssh_vm curl -fsS http://127.0.0.1:8080/v1/report
echo
echo "cloud-init applied the document on first boot and the probe's check passed"
