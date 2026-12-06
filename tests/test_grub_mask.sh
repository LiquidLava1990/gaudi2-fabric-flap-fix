#!/usr/bin/env bash
# Tests for scripts/grub_mask.sh on throwaway copies of a GRUB file. Run: bash tests/test_grub_mask.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=scripts/grub_mask.sh
source "$here/../scripts/grub_mask.sh"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
failures=0

check() {
  local name="$1" expected="$2" file="$3"
  local actual
  actual="$(grep '^GRUB_CMDLINE_LINUX_DEFAULT=' "$file")"
  if [ "$actual" = "$expected" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name"; echo "     expected: $expected"; echo "     actual:   $actual"
    failures=$((failures + 1))
  fi
}

new_grub() {
  printf 'GRUB_DEFAULT=0\nGRUB_CMDLINE_LINUX_DEFAULT="%s"\nGRUB_CMDLINE_LINUX=""\n' "$1" > "$work/grub"
}

new_grub "quiet splash iommu=pt"
add_mask "$work/grub"
check "adds mask after existing params" \
  'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash iommu=pt habanalabs.nic_ports_mask=0x3FFEFF"' "$work/grub"

add_mask "$work/grub"
check "adding twice keeps one mask" \
  'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash iommu=pt habanalabs.nic_ports_mask=0x3FFEFF"' "$work/grub"

if mask_present "$work/grub"; then echo "ok   mask_present sees the mask"; else echo "FAIL mask_present"; failures=$((failures + 1)); fi

remove_mask "$work/grub"
check "remove restores the original line" 'GRUB_CMDLINE_LINUX_DEFAULT="quiet splash iommu=pt"' "$work/grub"

if mask_present "$work/grub"; then echo "FAIL mask_present after remove"; failures=$((failures + 1)); else echo "ok   mask_present false after remove"; fi

new_grub ""
add_mask "$work/grub"
check "adds mask to an empty line" 'GRUB_CMDLINE_LINUX_DEFAULT="habanalabs.nic_ports_mask=0x3FFEFF"' "$work/grub"
remove_mask "$work/grub"
check "remove from a mask-only line" 'GRUB_CMDLINE_LINUX_DEFAULT=""' "$work/grub"

new_grub "habanalabs.nic_ports_mask=0x3FFFFF quiet"
remove_mask "$work/grub"
check "removes a different mask value at the start" 'GRUB_CMDLINE_LINUX_DEFAULT="quiet"' "$work/grub"

if grep -q '^GRUB_CMDLINE_LINUX=""$' "$work/grub"; then echo "ok   other GRUB lines untouched"; else echo "FAIL other lines changed"; failures=$((failures + 1)); fi

printf 'GRUB_DEFAULT=0\n' > "$work/grub"
if add_mask "$work/grub" 2>/dev/null; then echo "FAIL add_mask should refuse a file with no default line"; failures=$((failures + 1)); else echo "ok   add_mask refuses a file with no default line"; fi

if [ "$failures" -ne 0 ]; then echo "$failures FAILED"; exit 1; fi
echo "ALL PASS"
