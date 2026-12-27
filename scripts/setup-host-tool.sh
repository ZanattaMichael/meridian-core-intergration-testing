#!/usr/bin/env bash
# Installs one configuration management tool on this (Ubuntu) machine, and
# writes the MERIDIAN_* settings that make Meridian run it as root, for the
# host labs (labs/local/host-<tool>.lab.yaml). In GitHub Actions the settings go
# to $GITHUB_ENV; elsewhere they are printed for you to export.
#
#   scripts/setup-host-tool.sh ansible|salt|puppet|openvox|chef
set -euo pipefail
tool="${1:?usage: setup-host-tool.sh ansible|salt|puppet|openvox|chef}"
bin="${RUNNER_TEMP:-/tmp}/meridian-host-bin"
mkdir -p "$bin"
out="${GITHUB_ENV:-/dev/stdout}"

# A wrapper that runs PROGRAM as root with this PATH: packages, users and
# services can only be managed by root.
as_root() {
  local program="$1" name="$2"
  printf '#!/bin/sh\nexec sudo -n env PATH="%s" "%s" "$@"\n' "$PATH" "$program" >"$bin/$name"
  chmod +x "$bin/$name"
  echo "$bin/$name"
}

case "$tool" in
  ansible)
    pipx install --quiet ansible-core || pipx upgrade ansible-core
    export PATH="$HOME/.local/bin:$PATH"
    ansible-playbook --version | head -1
    # Ansible reaches this machine over SSH, as the CI user, with a key made now.
    command -v sshd >/dev/null || sudo apt-get install -y --no-install-recommends openssh-server
    mkdir -p ~/.ssh && chmod 700 ~/.ssh
    rm -f ~/.ssh/meridian_host ~/.ssh/meridian_host.pub
    ssh-keygen -q -t ed25519 -N '' -f ~/.ssh/meridian_host
    cat ~/.ssh/meridian_host.pub >>~/.ssh/authorized_keys
    chmod 600 ~/.ssh/authorized_keys
    sudo systemctl start ssh || sudo service ssh start
    ssh -i ~/.ssh/meridian_host -o StrictHostKeyChecking=no -o BatchMode=yes 127.0.0.1 true
    {
      echo "PATH=$PATH"
      echo "E2E_SSH_USER=$(id -un)"
      echo "E2E_SSH_PRIVATE_KEY<<KEY"
      cat ~/.ssh/meridian_host
      echo "KEY"
      echo "MERIDIAN_ANSIBLE_ARGS=--become --ssh-common-args '-o StrictHostKeyChecking=no'"
    } >>"$out"
    ;;
  salt)
    python3 -m venv "$bin/salt-venv"
    "$bin/salt-venv/bin/pip" install --quiet salt
    "$bin/salt-venv/bin/salt-call" --version
    echo "MERIDIAN_SALT_CALL=$(as_root "$bin/salt-venv/bin/salt-call" salt-call)" >>"$out"
    ;;
  puppet)
    sudo gem install puppet --no-document
    puppet --version
    echo "MERIDIAN_PUPPET=$(as_root "$(command -v puppet)" puppet)" >>"$out"
    ;;
  openvox)
    sudo gem install openvox --no-document
    echo "MERIDIAN_OPENVOX=$(as_root "$(command -v puppet)" openvox)" >>"$out"
    ;;
  chef)
    curl --fail --silent --show-error --location https://omnitruck.cinc.sh/install.sh | sudo bash -s -- -v 18
    cinc-client --version
    echo "MERIDIAN_CHEF_CLIENT=$(as_root "$(command -v cinc-client)" cinc-client)" >>"$out"
    ;;
  *) echo "unknown tool $tool" >&2; exit 2 ;;
esac
