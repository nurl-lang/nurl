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
#  WRITE: random operation sequences (tools/ext4/ops_model.py gen) are
#  applied to images through stdlib/fs/ext4fs.nu (tools/ext4/e4ops.nu)
#  and to a host copy of the tree (ops_model.py apply). e2fsck -fn must
#  call the image clean and the trees must be equal. Images include
#  indexed (htree) directories (e2fsck -D), so inserts split leaves and
#  grow the index; one case fills a directory until the index gains a
#  level, and others fill a new one until its first block is full and it
#  gets an index, whole and cut by a power loss.
#
#  CRASH: the same sequences, cut by a simulated power loss after N
#  device writes (blkfile_cut_after). The image is then replayed by this
#  driver AND, on a copy, by e2fsck's own journal replay: both must be
#  clean and list the same tree.
#
#  HOSTILE: images with random bytes changed in their metadata
#  (tools/ext4/mutate.py) are listed and written by binaries built with
#  ASan; any sanitizer report, signal or hang is a failure, a refusal
#  is not.
#
#  E4_QUICK=1 runs fewer cases (CI); the full run is the default.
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

# The tools are linked against the runtime this checkout has: in the
# sanitizer job that runtime is built with ASan (./build.sh --san), and a
# program not built the same way does not link against it.
if nm "$ROOT/stdlib/runtime.o" 2>/dev/null | grep -c __asan_ > /dev/null; then export NURL_SAN=1; fi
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
    # mkfs -d writes linear directories; e2fsck -D indexes them (htree,
    # in the volume's own hash), so lookups go through the index.
    if dumpe2fs -h "$img" 2>/dev/null | grep -q dir_index; then
        e2fsck -fyD "$img" > /dev/null 2>&1
        debugfs -R "htree_dump /sub" "$img" 2>/dev/null | grep -q 'Root node dump' || { fail "read $name: /sub did not become indexed"; return; }
        "$W/e4ls" "$img" | sort > "$W/$name.gotx" 2>&1
        if diff -q "$W/ref.txt" "$W/$name.gotx" > /dev/null; then
            echo "  ok read $name, indexed"
        else
            fail "read $name (indexed) differs:"; diff "$W/ref.txt" "$W/$name.gotx" | head -8 | sed 's/^/       /'
        fi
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

# ── the write half ───────────────────────────────────────────────
"$ROOT/nurl.sh" "$ROOT/tools/ext4/e4ops.nu" "$W/e4ops" > "$W/build.log" 2>&1 || { tail -20 "$W/build.log"; echo "  ext4: e4ops build failed"; exit 1; }
QUICK="${E4_QUICK:-0}"
B="$W/base"
mkdir -p "$B/sub" "$B/deep/er"
for i in $(seq 1 3000); do echo "$i" > "$B/sub/f$i"; done
head -c 200000 /dev/urandom > "$B/r.bin"
echo x > "$B/deep/er/x"

write_case() {  # name seed nops mkfs-args...
    local name="$1" seed="$2" nops="$3"; shift 3
    local d="$W/w_$name"
    rm -rf "$d"; mkdir -p "$d"
    cp -r "$B" "$d/model"; mkdir -p "$d/model/lost+found"
    truncate -s 256M "$d/img"
    MKE2FS_CONFIG="${CONF:-/etc/mke2fs.conf}" mkfs.ext4 -q -F -d "$B" "$@" "$d/img" > /dev/null 2>&1 || { fail "write $name: mkfs.ext4 failed"; return; }
    e2fsck -fyD "$d/img" > /dev/null 2>&1   # index the directories
    python3 -I "$ROOT/tools/ext4/ops_model.py" gen "$B" "$seed" "$nops" > "$d/ops.txt"
    python3 -I "$ROOT/tools/ext4/ops_model.py" apply "$d/model" "$d/ops.txt" || { fail "write $name: the model refused its own script"; return; }
    "$W/e4ops" "$d/img" "$d/ops.txt" > "$d/run.log" 2>&1 || echo "ERR exit $?" >> "$d/run.log"
    grep -q '^DONE' "$d/run.log" || { fail "write $name: e4ops did not finish"; tail -5 "$d/run.log" | sed 's/^/       /'; return; }
    if grep -q '^ERR' "$d/run.log"; then fail "write $name: an operation failed"; grep '^ERR' "$d/run.log" | head -3 | sed 's/^/       /'; return; fi
    if ! e2fsck -fn "$d/img" > "$d/fsck.log" 2>&1; then fail "write $name: e2fsck calls the image damaged"; head -12 "$d/fsck.log" | sed 's/^/       /'; return; fi
    python3 -I "$ROOT/tools/ext4/tree_digest.py" "$d/model" > "$d/ref.txt"
    { "$W/e4ls" "$d/img" || echo "ERR e4ls exit $?" >> "$d/run.log"; } | sort > "$d/got.txt"
    if grep -q '^ERR e4ls' "$d/run.log"; then fail "write $name: e4ls failed"; grep '^ERR e4ls' "$d/run.log" | sed 's/^/       /'; return; fi
    if diff -q "$d/ref.txt" "$d/got.txt" > /dev/null; then
        echo "  ok write $name ($(grep -c . "$d/ops.txt") operations, e2fsck clean, tree equal)"
    else
        fail "write $name: the tree differs from the model"; diff "$d/ref.txt" "$d/got.txt" | head -6 | sed 's/^/       /'
    fi
}

write_case default 21 600
write_case bs1024 22 600 -b 1024
write_case no_csum 23 600 -O ^metadata_csum
# Inserts into directories indexed with the other two hashes.
CONF="$W/mke2fs_tea.conf" write_case hash_tea 24 400
CONF="$W/mke2fs_legacy.conf" write_case hash_legacy 34 400
if [ "$QUICK" != 1 ]; then
    write_case bs2048_nouninit 25 1000 -b 2048 -O ^metadata_csum,^uninit_bg
    write_case no_journal 26 600 -O ^has_journal
    write_case no_64bit 27 600 -O ^64bit
    write_case no_flex 28 600 -O ^flex_bg
    write_case inode128 29 600 -I 128
    write_case csum_seed 30 600 -O metadata_csum_seed
    write_case largedir 31 600 -O large_dir
fi

# An indexed directory filled until its index grows a level (1 KiB
# blocks: the root holds ~120 leaves).
d="$W/htree"; mkdir -p "$d"; cp -r "$B" "$d/model"; mkdir -p "$d/model/lost+found"
truncate -s 256M "$d/img"; mkfs.ext4 -q -F -b 1024 -d "$B" "$d/img" > /dev/null 2>&1; e2fsck -fyD "$d/img" > /dev/null 2>&1
for i in $(seq 1 12000); do echo "write /sub/longer_name_for_the_htree_test_$i 0 10 $((i % 900 + 1))"; done > "$d/ops.txt"
python3 -I "$ROOT/tools/ext4/ops_model.py" apply "$d/model" "$d/ops.txt"
"$W/e4ops" "$d/img" "$d/ops.txt" > "$d/run.log" 2>&1 || echo "ERR exit $?" >> "$d/run.log"
lv=$(debugfs -R "htree_dump /sub" "$d/img" 2>/dev/null | grep -m1 -o 'Indirect levels: [0-9]')
python3 -I "$ROOT/tools/ext4/tree_digest.py" "$d/model" > "$d/ref.txt"; { "$W/e4ls" "$d/img" || echo "ERR e4ls exit $?" >> "$d/run.log"; } | sort > "$d/got.txt"
if grep -q '^ERR' "$d/run.log" || ! e2fsck -fn "$d/img" > /dev/null 2>&1 || ! diff -q "$d/ref.txt" "$d/got.txt" > /dev/null; then
    fail "htree growth: errors, e2fsck or a differing tree"
elif [ "$lv" != "Indirect levels: 1" ]; then
    fail "htree growth: the index did not gain a level ($lv)"
else
    echo "  ok htree: 12000 inserts into an indexed directory, the index grew a level, e2fsck clean"
fi

: > "$W/empty.txt"
# A directory made here gets an index when its first block is full, as
# Linux gives it one: with every hash, block size and checksum setting.
index_case() {  # name mkfs-args...
    local name="$1"; shift
    local d="$W/i_$name" wn cut bad=0 i
    mkdir -p "$d/model/lost+found"
    { echo "mkdir /new"; for i in $(seq 1 400); do echo "write /new/a_name_for_the_new_index_$i 0 10 $((i % 900 + 1))"; done
      for i in $(seq 1 3 400); do echo "unlink /new/a_name_for_the_new_index_$i"; done
      for i in $(seq 401 450); do echo "write /new/a_name_for_the_new_index_$i 0 10 $i"; done; } > "$d/ops.txt"
    truncate -s 64M "$d/base.img"; MKE2FS_CONFIG="${CONF:-/etc/mke2fs.conf}" mkfs.ext4 -q -F "$@" "$d/base.img" > /dev/null 2>&1; cp "$d/base.img" "$d/img"
    python3 -I "$ROOT/tools/ext4/ops_model.py" apply "$d/model" "$d/ops.txt"
    "$W/e4ops" "$d/img" "$d/ops.txt" > "$d/run.log" 2>&1 || echo "ERR exit $?" >> "$d/run.log"
    python3 -I "$ROOT/tools/ext4/tree_digest.py" "$d/model" > "$d/ref.txt"; { "$W/e4ls" "$d/img" || echo "ERR e4ls exit $?" >> "$d/run.log"; } | sort > "$d/got.txt"
    if grep -q '^ERR' "$d/run.log" || ! e2fsck -fn "$d/img" > "$d/fsck.log" 2>&1 || ! diff -q "$d/ref.txt" "$d/got.txt" > /dev/null; then
        fail "new index $name: errors, e2fsck or a differing tree"; grep '^ERR' "$d/run.log" | head -3; head -8 "$d/fsck.log"; return
    fi
    if [ "$name" = no_journal ]; then
        debugfs -R "htree_dump /new" "$d/img" 2> /dev/null | grep -q 'Root node dump' && fail "new index $name: an index made without a journal" || echo "  ok new index $name: none is made, 450 names, e2fsck clean, tree equal"
        return
    fi
    debugfs -R "htree_dump /new" "$d/img" 2> /dev/null | grep -q 'Root node dump' || { fail "new index $name: the directory has no index"; return; }
    wn=$(grep '^WRITES' "$d/run.log" | cut -d' ' -f2); case "$wn" in ''|*[!0-9]*) wn=0 ;; esac
    [ "$wn" -gt 10 ] || { fail "new index $name: the run reported no write count"; return; }
    for cut in $(python3 -I -c "import random; r=random.Random(5); print(' '.join(str(r.randrange(1, $wn)) for _ in range(8)))"); do
        cp "$d/base.img" "$d/x.img"
        "$W/e4ops" "$d/x.img" "$d/ops.txt" "$cut" > /dev/null 2>&1
        "$W/e4ops" "$d/x.img" "$W/empty.txt" > "$d/r.log" 2>&1
        grep -q '^DONE' "$d/r.log" && e2fsck -fn "$d/x.img" > /dev/null 2>&1 || { bad=$((bad + 1)); echo "       cut $cut: not clean after replay"; }
    done
    [ "$bad" -eq 0 ] && echo "  ok new index $name: 450 names, e2fsck clean, tree equal, 8 power cuts clean after replay" || fail "new index $name: $bad cuts"
}
index_case default
index_case bs1024 -b 1024
if [ "${E4_QUICK:-0}" != 1 ]; then
    index_case no_csum -O ^metadata_csum
    index_case no_journal -O ^has_journal
    CONF="$W/mke2fs_tea.conf" index_case hash_tea
    CONF="$W/mke2fs_legacy.conf" index_case hash_legacy
fi
# ── creating through a dangling symlink; a truncation long enough to
# commit in steps (a file scattered over 40 groups of 8 MiB) ───────
d="$W/special"; mkdir -p "$d/src"; ln -s made_by_the_link "$d/src/dl"
cp -a "$d/src" "$d/model"; mkdir -p "$d/model/lost+found"
{ echo "write /dl 0 10 3"
  for k in $(seq 0 40); do echo "write /big $((k * 8388608)) 4096 $((k + 1))"; done
  echo "trunc /big 1000"; echo "write /big 50000000 4096 7"; echo "write /keep 0 4096 9"
  for k in $(seq 0 40); do echo "write /big2 $((k * 8388608)) 4096 $((k + 1))"; done
  echo "unlink /big2"; } > "$d/ops.txt"
truncate -s 512M "$d/img"; mkfs.ext4 -q -F -b 1024 -d "$d/src" "$d/img" > /dev/null 2>&1
python3 -I "$ROOT/tools/ext4/ops_model.py" apply "$d/model" "$d/ops.txt"
cp "$d/img" "$d/base.img"
"$W/e4ops" "$d/img" "$d/ops.txt" > "$d/run.log" 2>&1 || echo "ERR exit $?" >> "$d/run.log"
python3 -I "$ROOT/tools/ext4/tree_digest.py" "$d/model" > "$d/ref.txt"; { "$W/e4ls" "$d/img" || echo "ERR e4ls exit $?" >> "$d/run.log"; } | sort > "$d/got.txt"
if grep -q '^ERR' "$d/run.log" || ! e2fsck -fn "$d/img" > "$d/fsck.log" 2>&1 || ! diff -q "$d/ref.txt" "$d/got.txt" > /dev/null; then
    fail "special: errors, e2fsck or a differing tree"; grep '^ERR' "$d/run.log" | head -3; head -8 "$d/fsck.log"; diff "$d/ref.txt" "$d/got.txt" | head -5
else
    echo "  ok special: create through a dangling symlink, a 41-group truncation and unlink in steps, e2fsck clean"
fi
cp "$d/base.img" "$d/full.img"; wn=$("$W/e4ops" "$d/full.img" "$d/ops.txt" | grep '^WRITES' | cut -d' ' -f2)
# Cuts are placed inside a measured run; a run that did not report its
# write count would place them all at 0 and test nothing.
case "$wn" in ''|*[!0-9]*) wn=0 ;; esac
[ "$wn" -gt 10 ] || fail "special: the measuring run reported no write count"
sbad=0
for cut in $(python3 -I -c "import random; r=random.Random(77); print(' '.join(str(r.randrange(1, $wn)) for _ in range(12)))"); do
    cp "$d/base.img" "$d/x.img"
    "$W/e4ops" "$d/x.img" "$d/ops.txt" "$cut" > /dev/null 2>&1
    "$W/e4ops" "$d/x.img" "$W/empty.txt" > "$d/r.log" 2>&1
    grep -q '^DONE' "$d/r.log" && e2fsck -fn "$d/x.img" > /dev/null 2>&1 || { sbad=$((sbad + 1)); echo "       cut $cut: not clean after replay and the orphan pass"; }
done
[ "$sbad" -eq 0 ] && echo "  ok special: 12 power cuts through the stepped truncation, clean after replay and the orphan pass" || fail "special: $sbad cuts"

# ── a conversion bigger than the cache: an ext3 file (block-mapped)
# over 40 groups of 1 MiB is written, so its map becomes extents and its
# indirect blocks — one bitmap per group — are freed in ONE transaction
d="$W/convert"; mkdir -p "$d/src" "$d/model"
python3 -I -c "import sys; open(sys.argv[1],'wb').write(bytes((k * 7 + k // 512) & 255 for k in range(40 << 20)))" "$d/src/big"
cp -a "$d/src/." "$d/model/"; mkdir -p "$d/model/lost+found"
echo "write /big 100 10 5" > "$d/ops.txt"
truncate -s 64M "$d/img"; mkfs.ext3 -q -F -b 1024 -g 1024 -N 128 -d "$d/src" "$d/img" > /dev/null 2>&1
tune2fs -O extents "$d/img" > /dev/null 2>&1
python3 -I "$ROOT/tools/ext4/ops_model.py" apply "$d/model" "$d/ops.txt"
# Both tools must also EXIT cleanly: a sanitizer report at exit (a leak)
# comes after the output looks complete.
ops_rc=0; "$W/e4ops" "$d/img" "$d/ops.txt" > "$d/run.log" 2>&1 || ops_rc=$?
python3 -I "$ROOT/tools/ext4/tree_digest.py" "$d/model" > "$d/ref.txt"
ls_rc=0; "$W/e4ls" "$d/img" > "$d/got.raw" 2>&1 || ls_rc=$?; sort "$d/got.raw" > "$d/got.txt"
if [ "$ops_rc" -ne 0 ] || [ "$ls_rc" -ne 0 ] || grep -q '^ERR' "$d/run.log" || ! grep -q '^DONE' "$d/run.log" || ! e2fsck -fn "$d/img" > "$d/fsck.log" 2>&1 || ! diff -q "$d/ref.txt" "$d/got.txt" > /dev/null; then
    fail "convert: exit $ops_rc/$ls_rc, errors, e2fsck or a differing tree"; grep -E '^ERR|DONE' "$d/run.log" | head -3; head -8 "$d/fsck.log"; diff "$d/ref.txt" "$d/got.txt" | head -5
else
    echo "  ok convert: a block-mapped file over 40 groups made extent-mapped in one transaction, e2fsck clean"
fi

# ── power cuts ───────────────────────────────────────────────────
crash_case() {  # name seed cuts mkfs-args...
    local name="$1" seed="$2" ncut="$3"; shift 3
    local d="$W/c_$name" bad=0 n=0
    rm -rf "$d"; mkdir -p "$d"
    truncate -s 128M "$d/base.img"
    mkfs.ext4 -q -F -d "$B" "$@" "$d/base.img" > /dev/null 2>&1; e2fsck -fyD "$d/base.img" > /dev/null 2>&1
    python3 -I "$ROOT/tools/ext4/ops_model.py" gen "$B" "$seed" 120 > "$d/ops.txt"
    cp "$d/base.img" "$d/full.img"
    local wn; wn=$("$W/e4ops" "$d/full.img" "$d/ops.txt" | grep '^WRITES' | cut -d' ' -f2)
    [ -n "$wn" ] && [ "$wn" -gt 10 ] || { fail "crash $name: no write count"; return; }
    for cut in $(python3 -I -c "import random; r=random.Random($seed); print(' '.join(str(r.randrange(1, $wn)) for _ in range($ncut)))"); do
        n=$((n + 1))
        cp "$d/base.img" "$d/x.img"
        "$W/e4ops" "$d/x.img" "$d/ops.txt" "$cut" > /dev/null 2>&1
        cp "$d/x.img" "$d/y.img"
        "$W/e4ops" "$d/x.img" "$W/empty.txt" > "$d/r.log" 2>&1       # our replay
        e2fsck -E journal_only -y "$d/y.img" > /dev/null 2>&1           # e2fsprogs' replay
        if ! grep -q '^DONE' "$d/r.log" || ! e2fsck -fn "$d/x.img" > /dev/null 2>&1 || ! e2fsck -fn "$d/y.img" > /dev/null 2>&1; then
            bad=$((bad + 1)); echo "       cut $cut: not clean after replay"; continue
        fi
        "$W/e4ls" "$d/x.img" | sort > "$d/lx"; "$W/e4ls" "$d/y.img" | sort > "$d/ly"
        diff -q "$d/lx" "$d/ly" > /dev/null || { bad=$((bad + 1)); echo "       cut $cut: the two replays disagree"; }
    done
    [ "$bad" -eq 0 ] && echo "  ok crash $name: $n power cuts, both replays clean and equal" || fail "crash $name: $bad of $n cuts"
}
crash_case default 31 $([ "$QUICK" = 1 ] && echo 8 || echo 25)
crash_case bs1024 32 $([ "$QUICK" = 1 ] && echo 6 || echo 20) -b 1024
[ "$QUICK" = 1 ] || crash_case no_csum 33 20 -O ^metadata_csum

# ── hostile images ───────────────────────────────────────────────
if NURL_SAN=1 "$ROOT/nurl.sh" "$ROOT/tools/ext4/e4ls.nu" "$W/e4ls_san" > "$W/build.log" 2>&1 \
   && NURL_SAN=1 "$ROOT/nurl.sh" "$ROOT/tools/ext4/e4ops.nu" "$W/e4ops_san" >> "$W/build.log" 2>&1; then
    H="$W/hostile"; mkdir -p "$H/src/sub"
    for i in $(seq 1 300); do echo "$i" > "$H/src/sub/file_number_$i"; done
    python3 -I -c "
f = open('$H/src/sparse', 'wb')
for k in range(200):
    f.seek(k * 4096); f.write(b'x' * 1024)
"
    ln -s sub/file_number_1 "$H/src/l1"; ln -s "$(printf 'y%.0s' $(seq 1 80))" "$H/src/l2"; echo hi > "$H/src/a"
    printf 'write /sub/new1 0 5000 3\nmkdir /d\nwrite /d/x 100 70000 4\nrename /sub/file_number_7 /d/y\nunlink /sub/file_number_9\ntrunc /sparse 9000\nwrite /sparse 300000 10 5\nrmdir /d\nunlink /a\n' > "$H/ops.txt"
    nmut=$([ "$QUICK" = 1 ] && echo 80 || echo 400)
    hbad=0
    for variant in "-b 1024 -O ^metadata_csum" "-b 4096"; do
        truncate -s 8M "$H/img"; rm -f "$H/img.meta"
        # shellcheck disable=SC2086
        mkfs.ext4 -q -F $variant -d "$H/src" "$H/img" > /dev/null 2>&1; e2fsck -fyD "$H/img" > /dev/null 2>&1
        for i in $(seq 1 "$nmut"); do
            rm -f "$H/m.img" "$H/m2.img"
            # A mutation that was not made is a failure of this pass, not a
            # refusal by the driver (which a missing image would look like).
            if ! python3 -I "$ROOT/tools/ext4/mutate.py" "$H/img" "$H/src" "$H/m.img" "$i" || ! cp "$H/m.img" "$H/m2.img"; then
                hbad=$((hbad + 1)); echo "       mutation $i [$variant]: the image was not made"; continue
            fi
            for prog in "$W/e4ls_san $H/m.img" "$W/e4ops_san $H/m2.img $H/ops.txt"; do
                # shellcheck disable=SC2086
                ASAN_OPTIONS=symbolize=0 timeout 60 $prog > /dev/null 2> "$H/err.txt"; rc=$?
                if [ "$rc" -ge 124 ] || grep -q 'AddressSanitizer\|LeakSanitizer\|runtime error\|panic' "$H/err.txt"; then
                    hbad=$((hbad + 1)); echo "       mutation $i [$variant] rc=$rc: $(grep -m1 'ERROR\|runtime error\|panic' "$H/err.txt")"
                fi
            done
        done
    done
    [ "$hbad" -eq 0 ] && echo "  ok hostile: $((nmut * 2)) mutated images, each listed and written under ASan, no report, no hang" || fail "hostile: $hbad findings"
else
    tail -5 "$W/build.log"; fail "the sanitized builds failed"
fi

echo "ext4 gate: $fails failure(s)"
[ "$fails" -eq 0 ]
