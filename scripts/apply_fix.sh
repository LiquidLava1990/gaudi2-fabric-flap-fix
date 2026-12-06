#!/usr/bin/env bash
# Apply the Gaudi 2 fabric flap fix. Run as root. A reboot is needed afterwards.
#
#   sudo ./apply_fix.sh              GRUB port mask + reboot guard (recommended)
#   sudo ./apply_fix.sh --patch      also the cable-aware driver patch
#   sudo ./apply_fix.sh --mask       only the GRUB port mask
#   sudo ./apply_fix.sh --guard      only the reboot guard
set -euo pipefail
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=scripts/grub_mask.sh
source "$here/grub_mask.sh"
# shellcheck source=scripts/driver_patch.sh
source "$here/driver_patch.sh"

GRUB_FILE="${GRUB_FILE:-/etc/default/grub}"
SYSCTL_FILE="/etc/sysctl.d/99-softlockup.conf"
PATCH_FILE="$here/../patches/gaudi2-cable-aware-reconfig-backoff.patch"

do_mask=0; do_guard=0; do_patch=0
case "${1:-}" in
  "")      do_mask=1; do_guard=1 ;;
  --patch) do_mask=1; do_guard=1; do_patch=1 ;;
  --mask)  do_mask=1 ;;
  --guard) do_guard=1 ;;
  *) echo "Unknown option '$1'. Use no option, --patch, --mask or --guard." >&2; exit 2 ;;
esac
[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0 $*" >&2; exit 1; }

if [ "$do_mask" -eq 1 ]; then
  if mask_present "$GRUB_FILE"; then
    echo "GRUB mask already present."
  else
    backup_grub "$GRUB_FILE"
    add_mask "$GRUB_FILE"
    update-grub
    echo "GRUB mask added: ${FLAP_MASK_PARAM}=${FLAP_MASK_VALUE}"
  fi
fi

if [ "$do_guard" -eq 1 ]; then
  install -m 0644 "$here/99-softlockup.conf" "$SYSCTL_FILE"
  sysctl --system >/dev/null
  echo "Reboot guard installed: $SYSCTL_FILE"
fi

if [ "$do_patch" -eq 1 ]; then
  apply_driver_patch "$(habana_version)" "$PATCH_FILE"
fi

echo "Done. Reboot, then check: grep -o 'nic_ports_mask=0x[0-9A-Fa-f]*' /proc/cmdline and bash $here/p9_delta.sh under load."
