#!/usr/bin/env bash
# Desktop lever: flips only the GRUB port mask on or off (apply_fix.sh --mask / revert_fix.sh --mask).
# ON = mask present, uncabled port 8 disabled, no port 9 flap storm (the working state).
# OFF = stock fabric, every external port enabled (only when cabling external NICs).
# Needs passwordless sudo for the two scripts, or run it from a terminal. Reboot to take effect.
set -uo pipefail
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
# shellcheck source=scripts/grub_mask.sh
source "$here/grub_mask.sh"

export DISPLAY="${DISPLAY:-:0}"
GRUB_FILE="${GRUB_FILE:-/etc/default/grub}"
TITLE="Fabric flap mask"

have_zenity() { command -v zenity >/dev/null 2>&1; }
say() { if have_zenity; then zenity --info --width=480 --title="$TITLE" --text="$1"; else echo "$1"; fi; }
fail() { if have_zenity; then zenity --error --width=480 --title="$TITLE" --text="$1"; else echo "$1" >&2; fi; exit 1; }
ask() {
  if have_zenity; then zenity --question --width=520 --title="$TITLE" --text="$1"; return; fi
  echo "$1"; read -rp "Proceed? [y/N] " answer; [ "$answer" = y ]
}

if mask_present "$GRUB_FILE"; then
  ask "The flap mask is ON (port 8 disabled, the working state).\n\nTurn it OFF? Every external port comes back and the port 9 flap protection is gone. Only do this when cabling external NICs. Reboot required." || exit 0
  script="$here/revert_fix.sh"
else
  ask "The flap mask is OFF (stock fabric).\n\nTurn it ON? This disables uncabled port 8, the cause of the port 9 flap storm. Reboot required." || exit 0
  script="$here/apply_fix.sh"
fi

if output="$(sudo -n "$script" --mask 2>&1)"; then
  say "$output\n\nReboot to take effect."
else
  fail "Failed, GRUB unchanged or restorable from $GRUB_FILE.bak.flapfix.*\n\n$output"
fi
