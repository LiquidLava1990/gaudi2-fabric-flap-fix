# Gaudi 2 fabric flap fix ("flap silencer")

Stops the port 9 link flap storm that collapses TP=8 serving on 8x Gaudi 2 (HL-225H) servers whose external scale-out ports are not cabled. Includes the fix, the undo, a guide, the reasoning, and check scripts.

Tested on: 8x HL-225H on a UBB X12DPG-OA6-GD2 board, Ubuntu 26.04, kernel 6.8.12, firmware fw-62.6.2-sec-11, habanalabs 1.24.0-1007 and 1.24.2-481.

## Is it working? (our server, 2026-12-06)

| Check | Result |
|---|---|
| GRUB mask on the running kernel | `nic_ports_mask=0x3FFEFF` |
| Reboot guard | `panic=300`, `softlockup_panic=0`, `watchdog_thresh=30` |
| Port 9 link | UP on all 8 cards |
| Port 9 toggles in a 60 s window, serving | 0 on every card |
| Port 9 local faults and uncorrectable codewords, 60 s | 0 on every card |
| Port 9 toggles since boot, worst card, 10 days up | 12 (it was about 7 per second before the fix) |

Corrected codewords keep counting, which is normal: forward error correction is doing its job, and the post-FEC error rate stays 0.

## The problem

Under a live TP=8 serve, one card's internal port 9 dropped about 7 times per second, about 146 "Port 9" kernel log lines per minute. Every drop stalls the all-reduce across the 8 cards, so throughput sawtoothed between 0 and 262 tok/s. In the worst case a NULL dereference in the port-status interrupt handler rebooted the box. At idle the flap stays below the logging threshold, so it looks harmless until the cards are under load.

## Why it happens (read from the driver source)

1. External port 8 (scale-out, uncabled, so DOWN on every card) shares MAC macro 4 with internal port 9, which belongs to the scale-up mesh between the 8 cards.
2. On Gaudi 2, `check_pcs_link()` retries a DOWN port about every 5 seconds, forever. Gaudi 3 backs off; Gaudi 2 does not.
3. Each retry PHY-resets port 8, and `port_9_reinit()` then toggles port 9 (driver comment and Habana bug SW-42306).
4. So a port that can never train keeps knocking over a port the TP=8 all-reduce depends on. Under load the toggles pile up into a storm.

The flap concentrated on the socket-0 bank (OAM 0 to 3). Reseating the cards and swapping the tray never cleared it, because the cause is the driver's retry loop, not one bad link. So the fix is in software.

## The fix: three parts

| Part | What it does | Needed? |
|---|---|---|
| GRUB mask `habanalabs.nic_ports_mask=0x3FFEFF` | Port 8 is never brought up, so nothing retries it and port 9 stays quiet | **Yes. This alone removes the cause.** |
| Reboot guard (`scripts/99-softlockup.conf`) | `kernel.panic=300`, `softlockup_panic=0`, `watchdog_thresh=30`: the box rides out a stray flap instead of rebooting | Recommended |
| Cable-aware driver patch (`patches/`) | A DOWN external port gets 4 retries (so a newly cabled NIC still trains), then one retry every 5 minutes. Internal ports and trained external ports are untouched. | Optional: protects any other uncabled external port |

**Mask math:** all ports = `0x3FFFFF` (ports 0 to 21). `0x3FFEFF` clears only bit 8, so port 8 is off and every other port stays on: the whole internal mesh, and any external port you cable later. If your uncabled external ports are different, clear their bits instead, or set `FLAP_MASK_VALUE` before running the scripts.

**Why GRUB and not modprobe.d:** a `modprobe.d` option lost a race with udev at boot and never applied. The mask has to be on the kernel command line.

## Apply

```bash
sudo ./scripts/apply_fix.sh            # GRUB mask + reboot guard (recommended)
sudo ./scripts/apply_fix.sh --patch    # also the driver patch
sudo reboot
```

Single parts: `--mask` or `--guard`. Every GRUB edit is backed up first (`/etc/default/grub.bak.flapfix.<time>`). The script is safe to run twice.

The driver patch was written against 1.24.0-1007 and also applies cleanly to 1.24.2-481. A driver upgrade replaces the source tree, so re-run `apply_fix.sh --patch` after every habanalabs upgrade. If the patch no longer applies, the script stops before changing anything.

## Undo ("unfix")

```bash
sudo ./scripts/revert_fix.sh           # remove everything: mask, reboot guard, driver patch
sudo reboot
```

Single parts: `--mask`, `--guard` or `--patch`. Only remove the mask if you are cabling the external scale-out ports; on an uncabled box the storm comes back.

## On and off: connecting a NIC

The mask is the on and off switch. It only turns off external port 8, so every other port, including any other external port you cable, keeps working with the fix on.

| You want to | Do this | Then |
|---|---|---|
| Cable a NIC into port 8 | Turn the mask **off**: `sudo ./scripts/revert_fix.sh --mask`, or the desktop toggle | Reboot, then plug in the cable. Port 8 trains and stops flapping port 9 once it is up. |
| Go back to an uncabled port 8 | Turn the mask **on**: `sudo ./scripts/apply_fix.sh --mask`, or the desktop toggle | Reboot. |

Leave the driver patch and the reboot guard in place either way. The [driver patch](patches/gaudi2-cable-aware-reconfig-backoff.patch) is the cable-aware part: a newly cabled external port still gets 4 quick retries, so it trains normally, and only a port that stays down drops to one retry every 5 minutes. With the mask off and port 8 still uncabled, the patch is what keeps the storm small.

**Desktop toggle:** `scripts/toggle_fabric_grub_flap.sh` shows whether the mask is on and flips it (it calls the apply or revert script with `--mask`, with zenity dialogs). It needs passwordless sudo for those two scripts, or run it from a terminal. To put it on the desktop as "Fabric flap mask (on and off)":

```bash
sed "s#INSTALL_DIR#$PWD#g" scripts/fabric-flap-toggle.desktop > ~/.local/share/applications/fabric-flap-toggle.desktop
cp ~/.local/share/applications/fabric-flap-toggle.desktop ~/Desktop/   # optional desktop icon
```

## Check it

```bash
bash scripts/fab_dump.sh     # toggles, faults and codeword counters for ports 8, 9 and 10 on every card
# then, with a TP=8 serve under load:
bash scripts/p9_delta.sh     # 60 s per-card change in port 9 toggles and faults (log: $OUT, default /tmp/p9_delta.log)
```

Set `CARDS` in both scripts to your cards' PCI bus ids (`hl-smi -L`).

**Working:** port 9 toggles and local faults stay at 0 per minute on every card under load, and throughput stops sawtoothing. **If one card still flaps with the mask on,** its port 9 is marginal by itself: that is mechanical (reseat that OAM, check standoff flatness).

For a live view, the [gaudi2-cockpit](https://github.com/LiquidLava1990/gaudi2-cockpit) dashboard shows per-card flap counts and a port 9 line.

## Tests

```bash
bash tests/test_grub_mask.sh     # GRUB add and remove logic on throwaway files
```

## What we tried that is not needed

- **Fixed SerDes taps** (`phy_force_first_tx_taps_cfg=1`): about no effect in A/B; the mask alone settled the fabric.
- **`nic_pcs_fail_threshold` 8 to 30:** applies to Gaudi 1 only. Gaudi 2 retrains through `retry_cnt` and `NIC_PHY_PCS_LINK_DOWN_TH_S`.
- **A first, blunter patch** ([patches/gaudi2-port9-skip-down-external.patch](patches/gaudi2-port9-skip-down-external.patch), the one that sat on the server desktop): it skips every retry of a down external port. It works and also applies cleanly to 1.24.2-481, but a NIC cabled after boot never trains while it is in, so it has to come out before you cable one. The cable-aware patch replaced it; the scripts only install the cable-aware one. To try the blunt one by hand: `cd /usr/src/habanalabs-<ver> && sudo patch -p1 -b -z .orig.flapfix < .../gaudi2-port9-skip-down-external.patch`, then `sudo dkms build habanalabs/<ver> --force && sudo dkms install habanalabs/<ver> --force` and reboot. Undo: copy `gaudi2_cn_phy.c.orig.flapfix` back and rebuild the same way.
