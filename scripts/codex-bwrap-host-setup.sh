#!/usr/bin/env bash
# Run on the Coder Docker host, never from a workspace container.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run this script with sudo on the Coder Docker host." >&2
  exit 1
fi
if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --container --quiet; then
  echo "Refusing to change host policy from inside a container." >&2
  exit 1
fi
if [[ ! -w /sys/kernel/security/apparmor/.load ]]; then
  echo "The host AppArmor policy interface is unavailable or not writable." >&2
  exit 1
fi

# shellcheck source=/dev/null
source /etc/os-release
if [[ $ID != ubuntu || $VERSION_ID != 24.04 ]]; then
  echo "This repair is for Ubuntu 24.04. Review the distribution's bubblewrap profile instead." >&2
  exit 1
fi

apt-get -o DPkg::Lock::Timeout=120 update
DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=120 install -y --no-install-recommends apparmor-profiles apparmor-utils

source_profile=/usr/share/apparmor/extra-profiles/bwrap-userns-restrict
target_profile=/etc/apparmor.d/bwrap-userns-restrict
if [[ ! -f $source_profile ]]; then
  echo "The installed distribution package does not provide the expected bubblewrap profile." >&2
  exit 1
fi
apparmor_parser -Q -T "$source_profile"
if [[ -e $target_profile ]] && ! cmp -s "$source_profile" "$target_profile"; then
  echo "An existing different profile is present at $target_profile; review it manually. Nothing was replaced." >&2
  exit 1
fi
install -m 0644 "$source_profile" "$target_profile"
apparmor_parser -r "$target_profile"

echo "Loaded the distribution bubblewrap profile. No global sysctl was changed."
echo "Now verify inside your workspace as its normal user: codex sandbox -- /usr/bin/true"
echo "If that fails, inspect the host AppArmor audit log for the denying profile."
