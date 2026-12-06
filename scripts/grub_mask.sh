#!/usr/bin/env bash
# Shared GRUB helpers for the Gaudi 2 fabric flap fix. Source this file; it only edits text.
# The mask lives inside GRUB_CMDLINE_LINUX_DEFAULT="..." in /etc/default/grub.

FLAP_MASK_PARAM="habanalabs.nic_ports_mask"
FLAP_MASK_VALUE="${FLAP_MASK_VALUE:-0x3FFEFF}"

# True when the GRUB file already carries a nic_ports_mask on the default command line.
mask_present() {
  local grub_file="$1"
  grep -Eq "^GRUB_CMDLINE_LINUX_DEFAULT=\"[^\"]*${FLAP_MASK_PARAM}=" "$grub_file"
}

# Adds the mask once (idempotent). Fails loudly if the file has no default command line.
add_mask() {
  local grub_file="$1"
  if ! grep -q '^GRUB_CMDLINE_LINUX_DEFAULT="' "$grub_file"; then
    echo "No GRUB_CMDLINE_LINUX_DEFAULT=\"...\" line in $grub_file: add the mask by hand." >&2
    return 1
  fi
  mask_present "$grub_file" && return 0
  sed -i -E "s#^(GRUB_CMDLINE_LINUX_DEFAULT=\"[^\"]*)\"#\1 ${FLAP_MASK_PARAM}=${FLAP_MASK_VALUE}\"#" "$grub_file"
  sed -i -E 's#^GRUB_CMDLINE_LINUX_DEFAULT=" +#GRUB_CMDLINE_LINUX_DEFAULT="#' "$grub_file"
}

# Removes any nic_ports_mask value and tidies the spaces it leaves behind.
remove_mask() {
  local grub_file="$1"
  sed -i -E "/^GRUB_CMDLINE_LINUX_DEFAULT=/{
    s# *${FLAP_MASK_PARAM}=[^ \"]*##g
    s#=\" +#=\"#
    s# +\"\$#\"#
  }" "$grub_file"
}

# Copies the GRUB file aside with a timestamp before any edit.
backup_grub() {
  local grub_file="$1"
  cp -a "$grub_file" "$grub_file.bak.flapfix.$(date +%Y%m%d_%H%M%S)"
}
