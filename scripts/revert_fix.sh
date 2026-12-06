#!/usr/bin/env bash
# Undo the Gaudi 2 fabric flap fix. Run as root. A reboot is needed afterwards.
# Only undo the mask if you are cabling the external scale-out ports: without it the
# port 9 flap storm comes back on an uncabled box.
#
#   sudo ./revert_fix.sh             undo everything (mask, reboot guard, driver patch if present)
#   sudo ./revert_fix.sh --mask      only remove the GRUB port mask
#   sudo ./revert_fix.sh --guard     only remove the reboot guard
#   sudo ./revert_fix.sh --patch     only restore the stock driver files
set -euo pipefail
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=scripts/grub_mask.sh
source "$here/grub_mask.sh"
# shellcheck source=scripts/driver_patch.sh
source "$here/driver_patch.sh"

GRUB_FILE="${GRUB_FILE:-/etc/default/grub}"
SYSCTL_FILE="/etc/sysctl.d/99-softlockup.conf"

do_mask=0; do_guard=0; do_patch=0
case "${1:-}" in
  "")      do_mask=1; do_guard=1; do_patch=1 ;;
  --mask)  do_mask=1 ;;
  --guard) do_guard=1 ;;
  --patch) do_patch=1 ;;
  *) echo "Unknown option '$1'. Use no option, --mask, --guard or --patch." >&2; exit 2 ;;
esac
[ "$(id -u)" -eq 0 ] || { echo "Run as root: sudo $0 $*" >&2; exit 1; }

if [ "$do_mask" -eq 1 ]; then
  if mask_present "$GRUB_FILE"; then
    backup_grub "$GRUB_FILE"
    remove_mask "$GRUB_FILE"
    update-grub
    echo "GRUB mask removed."
  else
    echo "GRUB mask not present."
  fi
fi

if [ "$do_guard" -eq 1 ]; then
  if [ -f "$SYSCTL_FILE" ]; then
    rm -f "$SYSCTL_FILE"
    echo "Reboot guard removed; the kernel defaults return at the next reboot."
  else
    echo "Reboot guard not installed."
  fi
fi

if [ "$do_patch" -eq 1 ]; then
  if version="$(habana_version 2>/dev/null)"; then
    revert_driver_patch "$version"
  else
    echo "No habanalabs DKMS module found; skipping the driver patch."
  fi
fi

echo "Done. Reboot to finish."
