#!/usr/bin/env bash
# Shared helpers for the cable-aware habanalabs driver patch. Source this file.

PATCH_MARKER="CABLE-AWARE FLAP FIX"
PATCH_FILES=(gaudi2_cn_phy.c gaudi2_cn.h)
GAUDI2_CN_SUBDIR="drivers/net/ethernet/intel/hbl_cn/gaudi2"

# Installed habanalabs DKMS version, or $HABANA_VERSION when set.
habana_version() {
  if [ -n "${HABANA_VERSION:-}" ]; then echo "$HABANA_VERSION"; return 0; fi
  local version
  version="$(dkms status habanalabs 2>/dev/null | sed -n 's#^habanalabs/\([^,]*\),.*installed.*#\1#p' | head -1)"
  if [ -z "$version" ]; then
    echo "No installed habanalabs DKMS module found; set HABANA_VERSION=<version>." >&2
    return 1
  fi
  echo "$version"
}

habana_src_dir() { echo "/usr/src/habanalabs-$1"; }

patch_applied() {
  grep -q "$PATCH_MARKER" "$(habana_src_dir "$1")/$GAUDI2_CN_SUBDIR/gaudi2_cn_phy.c"
}

rebuild_driver() {
  local version="$1"
  dkms build -m habanalabs -v "$version" --force
  dkms install -m habanalabs -v "$version" --force
}

apply_driver_patch() {
  local version="$1" patch_file="$2"
  local src driver_dir file
  src="$(habana_src_dir "$version")"
  driver_dir="$src/$GAUDI2_CN_SUBDIR"
  if patch_applied "$version"; then echo "Driver patch already in habanalabs $version."; return 0; fi
  if ! patch --dry-run -p1 -d "$src" < "$patch_file" >/dev/null; then
    echo "The patch does not apply cleanly to habanalabs $version. Port it by hand; nothing was changed." >&2
    return 1
  fi
  for file in "${PATCH_FILES[@]}"; do cp -a "$driver_dir/$file" "$driver_dir/$file.pre_cableaware"; done
  patch -p1 -d "$src" < "$patch_file"
  rebuild_driver "$version"
}

revert_driver_patch() {
  local version="$1"
  local driver_dir file
  driver_dir="$(habana_src_dir "$version")/$GAUDI2_CN_SUBDIR"
  if ! patch_applied "$version"; then echo "Driver patch is not in habanalabs $version; nothing to revert."; return 0; fi
  for file in "${PATCH_FILES[@]}"; do
    if [ ! -f "$driver_dir/$file.pre_cableaware" ]; then
      echo "Missing $driver_dir/$file.pre_cableaware; reinstall the stock habanalabs $version package instead." >&2
      return 1
    fi
  done
  for file in "${PATCH_FILES[@]}"; do cp -a "$driver_dir/$file.pre_cableaware" "$driver_dir/$file"; done
  rebuild_driver "$version"
}
