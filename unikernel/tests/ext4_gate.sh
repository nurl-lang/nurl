#!/usr/bin/env bash
# ============================================================
#  unikernel/tests/ext4_gate.sh — a guest with two ext4 volumes, mounted
#  where `vfs.fstab` says, exactly as Unikraft Cloud states them.
#
#  WHAT IT PROVES:
#   1. `vfs.fstab="bd0:/www:ext4:1:… bd1:/data:ext4:0:…"` mounts the
#      first disk read-only at /www (flags bit 0) and the second
#      read-write at /data; `ls /` shows both mount points.
#   2. /www is a volume mkfs.ext4 built from a host tree: the guest reads
#      its files and their modification times, and cannot write it.
#   3. /data starts BLANK (all zeros, a fresh platform volume): the guest
#      formats it on the first boot, then writes, makes a directory,
#      renames, and refuses a rename across the two volumes.
#   4. It boots three times; each boot sees the previous one's counter.
#   5. e2fsck -fn calls both images clean, and debugfs (code that shares
#      nothing with the guest) reads back what the guest wrote.
#
#  Skips (loudly, exit 0) when qemu-system-x86_64 or mkfs.ext4 is
#  missing. Everything else is a failure.
# ============================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
QEMU="${QEMU:-${NURL_QEMU:-qemu-system-x86_64}}"
export QEMU   # run_qemu.sh reads it too
command -v "$QEMU" >/dev/null 2>&1 || { echo "SKIP ext4 volumes: no $QEMU"; exit 0; }
command -v mkfs.ext4 >/dev/null 2>&1 || { echo "SKIP ext4 volumes: no mkfs.ext4"; exit 0; }
command -v debugfs >/dev/null 2>&1 || { echo "SKIP ext4 volumes: no debugfs"; exit 0; }

W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
fails=0
note() { printf '     %s\n' "$*"; }
fail() { echo "  ext4 volumes: $*"; fails=$((fails + 1)); }

if ! "$ROOT/unikernel/build_unikernel.sh" --disk "$ROOT/unikernel/demos/volumes.nu" \
        -o "$W/vol.elf" --out-dir "$W" > "$W/build.log" 2>&1; then
    echo "  ext4 volumes: build failed"; sed 's/^/     /' "$W/build.log" | head -20; exit 1
fi

mkdir -p "$W/www/assets"
echo "hello from the www volume" > "$W/www/index.html"
echo "console.log(1)" > "$W/www/assets/app.js"
touch -d '2026-01-02 03:04:05 UTC' "$W/www/index.html"
want_mtime=$(date -d '2026-01-02 03:04:05 UTC' +%s)
truncate -s 32M "$W/www.img"
mkfs.ext4 -q -F -d "$W/www" "$W/www.img" || { fail "mkfs.ext4 failed"; exit 1; }
truncate -s 16M "$W/data.img"     # blank: the guest formats it

boot() {
    NURL_APPEND='vfs.fstab="bd0:/www:ext4:1:discard:mkmp bd1:/data:ext4:0:discard:mkmp"' \
    "$ROOT/unikernel/run_qemu.sh" "$W/vol.elf" -t 90 -- \
        -drive file="$W/www.img",format=raw,if=none,id=d0 -device virtio-blk-device,drive=d0 \
        -drive file="$W/data.img",format=raw,if=none,id=d1 -device virtio-blk-device,drive=d1 2>&1
}

for n in 0 1 2; do
    out=$(boot); brc=$?
    # A guest that printed everything and then did not stop is a failure
    # too (run_qemu.sh says 124 for a timeout).
    [ "$brc" -eq 0 ] || fail "boot $((n + 1)): run_qemu.sh exit status $brc"
    for want in "root: www" "root: data" "www index: hello from the www volume" \
                "www index mtime: $want_mtime" "www sub file: yes" "www is read-only: yes" \
                "boots_before=$n" "counter written: yes" "dir made: yes" "big written: yes" \
                "big size=200000" "renamed: yes" "data: big.txt" "cross-volume rename refused: yes"; do
        case "$out" in
            *"$want"*) ;;
            *) fail "boot $((n + 1)): missing '$want'"; printf '%s\n' "$out" | tail -25 | sed 's/^/     /'; break ;;
        esac
    done
done

for img in www data; do
    if fo=$(e2fsck -fn "$W/$img.img" 2>&1); then
        note "e2fsck $img: $(printf '%s' "$fo" | tail -1)"
    else
        fail "e2fsck calls the $img volume damaged"; printf '%s\n' "$fo" | head -12 | sed 's/^/     /'
    fi
done
got=$(debugfs -R "cat /boots.txt" "$W/data.img" 2>/dev/null)
[ "$got" = 3 ] && note "debugfs reads /data/boots.txt = 3" || fail "debugfs reads /data/boots.txt as '$got', want 3"
gsz=$(debugfs -R "stat /big.txt" "$W/data.img" 2>/dev/null | grep -o 'Size: [0-9]*' | head -1)
[ "$gsz" = "Size: 200000" ] && note "debugfs: /big.txt is 200000 bytes" || fail "debugfs: /big.txt is '$gsz'"

[ "$fails" -eq 0 ] && echo "  ext4 volumes: two vfs.fstab volumes (one blank, formatted by the guest), three boots, e2fsck and debugfs agree"
exit $fails
