#!/usr/bin/env bash
# Downloads, on the runner, what the Windows VM needs for DSC v3 over SSH, into
# one directory that Ansible copies from (environments/windows/aws-configure.yaml):
#
#   DIR/PowerShell-x64.msi   PowerShell 7, for the sshd `powershell` subsystem
#   DIR/dsc.zip              the dsc command
#   DIR/Modules/             DscPipelineRunner and what it loads
#
#   scripts/fetch-windows-tools.sh DIR
#
# The VM has no internet route, so nothing is downloaded there.
set -euo pipefail
dir="${1:?usage: fetch-windows-tools.sh DIR}"
pwsh_version="${E2E_PWSH_VERSION:-7.7.1}"
dsc_version="${E2E_DSC_VERSION:-3.3.0}"
mkdir -p "$dir/Modules"
curl -fsSL --retry 3 -o "$dir/PowerShell-x64.msi" \
  "https://github.com/PowerShell/PowerShell/releases/download/v$pwsh_version/PowerShell-$pwsh_version-win-x64.msi"
curl -fsSL --retry 3 -o "$dir/dsc.zip" \
  "https://github.com/PowerShell/DSC/releases/download/v$dsc_version/DSC-$dsc_version-x86_64-pc-windows-msvc.zip"
pwsh -NoProfile -Command "Set-PSRepository -Name PSGallery -InstallationPolicy Trusted; Save-Module -Name Dsc.PipelineRunner, Datum.InvokeCommand -Path '$dir/Modules' -Repository PSGallery"
ls -la "$dir" "$dir/Modules"
