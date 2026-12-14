#!/usr/bin/env bash
# ============================================================
#  tools/ext4_gate.sh — the ext4 driver (stdlib/fs/ext4*.nu) against
#  the format's own tools.
#
#  READ: images that mkfs.ext4 builds from a known tree, in every layout
#  the driver claims (feature sets, block sizes, inode sizes, ext2/ext3
#  block maps, deep extent trees, sparse files, a large indexed
#  directory), are listed by tools/ext4/e4ls.nu and compared line for
#  line with the tree they were built from (tools/ext4/tree_digest.py).
#
#  Skips (loudly, exit 0) when mkfs.ext4 or python3 is missing.
# ============================================================
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
command -v mkfs.ext4 >/dev/null 2>&1 || { echo "SKIP ext4: no mkfs.ext4"; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "SKIP ext4: no python3"; exit 0; }
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
fails=0
fail() { echo "  ext4: FAIL $*"; fails=$((fails + 1)); }
export LC_ALL=C

"$ROOT/nurl.sh" "$ROOT/tools/ext4/e4ls.nu" "$W/e4ls" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; echo "  ext4: e4ls build failed"; exit 1; }

# ── the source tree ──────────────────────────────────────────────
T="$W/tree"
mkdir -p "$T/sub/deeper/deepest" "$T/big" "$T/empty"
echo hello > "$T/a.txt"
printf '' > "$T/zero"
head -c 300000 /dev/urandom > "$T/big/random.bin"
head -c 5000000 /dev/urandom > "$T/big/five_mb.bin"
ln -s a.txt "$T/link"
ln -s /sub/deeper "$T/abs_link"
ln -s "$(printf 'x%.0s' $(seq 1 100))" "$T/long_link_target"   # a slow symlink (>= 60 bytes)
for i in $(seq 1 3000); do echo "$i" > "$T/sub/f$i"; done        # an htree directory
echo deep > "$T/sub/deeper/deepest/file"
printf 'n\xc3\xa4m\xc3\xab' > "$T/sub/$(printf 'utf8-\xc3\xa5\xc3\xa4\xc3\xb6')"
python3 -I - "$T/sparse.bin" <<'PY'
import sys
# A sparse file with 2000 one-block islands: thousands of extents, so the
# tree is two levels deep at 1 KiB blocks and one at 4 KiB.
with open(sys.argv[1], 'wb') as f:
    for k in range(2000):
        f.seek(k * 8192)
        f.write(bytes([k % 251]) * 1024)
PY
python3 -I "$ROOT/tools/ext4/tree_digest.py" "$T" > "$W/ref0.txt"
# mkfs adds lost+found.
{ cat "$W/ref0.txt"; echo "d /lost+found"; } | sort > "$W/ref.txt"

read_case() {  # name mkfs-args...
    local name="$1"; shift
    local img="$W/$name.img"
    rm -f "$img"; truncate -s 64M "$img"
    if ! MKE2FS_CONFIG="${CONF:-/etc/mke2fs.conf}" mkfs.ext4 -q -F -d "$T" "$@" "$img" > "$W/mkfs.log" 2>&1; then
        fail "$name: mkfs.ext4 $* failed: $(head -2 "$W/mkfs.log")"; return
    fi
    "$W/e4ls" "$img" | sort > "$W/$name.got" 2>&1
    if diff -q "$W/ref.txt" "$W/$name.got" > /dev/null; then
        echo "  ok read $name ($(wc -l < "$W/$name.got") entries)"
    else
        fail "read $name differs:"; diff "$W/ref.txt" "$W/$name.got" | head -8 | sed 's/^/       /'
    fi
}

read_case default
read_case no_csum      -O ^metadata_csum
read_case no_csum_no_uninit -O ^metadata_csum,^uninit_bg
read_case no_64bit     -O ^64bit
read_case no_flex      -O ^flex_bg
read_case no_journal   -O ^has_journal
read_case bs1024       -b 1024
read_case bs2048       -b 2048
read_case inode128     -I 128
read_case csum_seed    -O metadata_csum_seed
read_case largedir     -O large_dir
read_case ext3         -t ext3
read_case ext2         -t ext2
read_case ext3_bs1024  -t ext3 -b 1024
# The directory hash is a mke2fs.conf setting, not a flag.
for alg in tea legacy; do
    awk -v alg="$alg" '{ print } /^\[defaults\]/ { print "\thash_alg = " alg }' /etc/mke2fs.conf > "$W/mke2fs_$alg.conf"
    CONF="$W/mke2fs_$alg.conf" read_case "hash_$alg"
    dumpe2fs -h "$W/hash_$alg.img" 2>/dev/null | grep -Eq "Default directory hash: +$alg" || fail "hash_$alg: the image does not use the $alg hash"
done

echo "ext4 gate: $fails failure(s)"
[ "$fails" -eq 0 ]
