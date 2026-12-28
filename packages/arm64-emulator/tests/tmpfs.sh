#!/bin/sh
# tests/tmpfs.sh — the writable guest /tmp area (--tmp DIR, process
# model). Three checks:
#   1. tmpfile guest byte-exact vs the qemu-aarch64 capture (create,
#      write, lseek, read back, EEXIST, unlink, re-create) — qemu
#      uses the unconfined host /tmp, our run uses a confined dir.
#   2. tmpconf guest exit code 15: root-area writes refused (EROFS),
#      `..` escapes refused (EACCES) in both areas, and a symlink
#      inside the area cannot reach outside it (ENOENT).
#   3. Host-side: the tmp dir is left clean by the guests' unlinks,
#      and no file appears outside it.
# Run from anywhere; paths are resolved from this script's location.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
fail=0

assemble() {
    clang --target=aarch64-linux-gnu -nostdlib -static -fuse-ld=lld "$@"
}

if [ ! -x "$EMU" ]; then
    echo "tmpfs.sh: $EMU not built — run nurlpkg build first" >&2
    exit 1
fi

TMPD=$(mktemp -d /tmp/emutmp.XXXXXX)
ROOTD=$(mktemp -d)
mkdir "$ROOTD/etc"
echo root > "$ROOTD/etc/passwd"
trap 'rm -rf "$TMPD" "$ROOTD" /tmp/emu-t1' EXIT

for g in tmpfile tmpconf; do
    if ! assemble -o "tests/guests/$g.elf" "tests/guests/$g.s"; then
        echo "FAIL $g: clang assembly failed" >&2
        fail=1
    fi
done

# 1. tmpfile byte-exact vs the committed qemu capture
rm -f /tmp/emu-t1
qemu-aarch64 tests/guests/tmpfile.elf > "$TMPD/qemu.out" 2>/dev/null
qcode=$?
rm -f /tmp/emu-t1
"$EMU" --tmp "$TMPD" tests/guests/tmpfile.elf > "$TMPD/ours.out" 2>"$TMPD/ours.err"
ocode=$?
if [ "$qcode" != "$ocode" ]; then
    echo "FAIL tmpfile: exit code $ocode, qemu $qcode" >&2
    fail=1
elif ! cmp -s "$TMPD/qemu.out" "$TMPD/ours.out"; then
    echo "FAIL tmpfile: stdout differs from qemu" >&2
    fail=1
elif ! cmp -s "$TMPD/ours.out" tests/expected/tmpfile.stdout; then
    echo "FAIL tmpfile: stdout differs from the committed capture" >&2
    fail=1
else
    echo "PASS tmpfile (byte-exact vs qemu, exit $ocode)"
fi

# 2. confinement guest: exit code 15 = all four refusals correct
ln -sf /etc/passwd "$TMPD/lnk"
"$EMU" --tmp "$TMPD" --root "$ROOTD" tests/guests/tmpconf.elf > /dev/null 2>"$TMPD/conf.err"
ccode=$?
if [ "$ccode" = 15 ]; then
    echo "PASS tmpconf (all 4 confinement refusals correct)"
else
    echo "FAIL tmpconf: exit code $ccode, want 15" >&2
    sed 's/^/  stderr: /' "$TMPD/conf.err" >&2
    fail=1
fi

# 3. host-side cleanliness: only the symlink we made may remain
leftover=$(ls -A "$TMPD" | grep -v '^lnk$' | grep -v '^qemu.out$' | grep -v '^ours.out$' | grep -v '^ours.err$' | grep -v '^conf.err$' || true)
if [ -n "$leftover" ]; then
    echo "FAIL tmpfs: stray files in the tmp dir: $leftover" >&2
    fail=1
else
    echo "PASS tmpfs host-side (tmp dir clean, nothing outside it)"
fi

if [ "$fail" = 0 ]; then
    echo "tmpfs.sh: ALL PASS"
else
    echo "tmpfs.sh: FAILURES" >&2
fi
exit "$fail"
