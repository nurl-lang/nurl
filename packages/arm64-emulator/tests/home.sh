#!/bin/sh
# tests/home.sh — a writable guest $HOME (--home DIR),
# static busybox sh as /bin/sh in the rootfs view, shebang
# (binfmt_script) execve, and the NURL toolchain wrapper scripts
# (nurl/bin/* are POSIX sh) running inside the emulator.
#
# The reference for script chains (tests/README.md): qemu-user
# 8.2 forwards a guest execve of a SCRIPT to the host kernel, which
# applies the shebang with the HOST /bin/sh (x86-64) — the script would
# run as host code, not emulated aarch64 (verified: a guest script
# printing `uname -m` says x86_64 under plain qemu-user). tests/bin/proot
# (see tests/README.md) confines the qemu reference to the same
# rootfs view as our --root and, with -q /usr/bin/qemu-aarch64, prepends
# qemu to every foreign exec — including shebang interpreters — so the
# whole chain runs as emulated aarch64 code (the same script says
# aarch64). All comparisons below are byte-exact against that reference
# in the same clean env.
#
# Requires: a built ./arm64-emulator, the rootfs at tests/rootfs-arm64
# (with bin/busybox + bin/sh + applet symlinks), tests/bin/proot, and
# qemu-aarch64 on the host.

set -u
cd "$(dirname "$0")/.."

EMU=./arm64-emulator
ROOT=tests/rootfs-arm64
RABS=$PWD/$ROOT
PROOT=tests/bin/proot
QEMU=/usr/bin/qemu-aarch64
BB=$ROOT/bin/busybox
fail=0

for f in "$EMU" "$PROOT" "$QEMU" "$BB" "$ROOT/nurl/bin/nurl"; do
    if [ ! -e "$f" ]; then
        echo "home.sh: missing $f" >&2
        exit 1
    fi
done

# run_ours: clean env, --root + --tmp + --home, guest argv as given
HO=$(mktemp -d)      # our --home host dir
TO=$(mktemp -d)      # our --tmp host dir (fixture scripts live here)
run_ours() {
    timeout 120 env -i PATH="/usr/bin:/bin" HOME=/tmp \
        "$EMU" --root "$ROOT" --tmp "$TO" --home "$HO" "$@" 2>/dev/null
}
# run_ref: the true-emulated proot+qemu reference. Guest /tmp and
# /home/guest are bound to the SAME host dirs our side uses, so both
# sides see identical guest-path views; HOME is set directly (our side
# rewrites it to /home/guest when --home is given).
HOREF=$(mktemp -d)
run_ref() {
    timeout 120 env -i PATH="/usr/bin:/bin" HOME=/home/guest \
        "$PROOT" -r "$RABS" -q "$QEMU" -b /lib64 -b /lib/x86_64-linux-gnu \
        -b "$TO":/tmp -b "$HOREF":/home/guest \
        /bin/busybox "$@" 2>/dev/null
}

check() { # $1 name, $2 ours-out, $3 ref-out, $4 ours-rc, $5 ref-rc
    if [ "$4" != "$5" ]; then
        echo "FAIL $1: rc $4 vs reference $5" >&2
        fail=1
    elif ! cmp -s "$2" "$3"; then
        echo "FAIL $1: stdout differs from reference" >&2
        diff "$3" "$2" | head -5 >&2
        fail=1
    else
        echo "PASS $1 (rc=$4, byte-exact vs true-emulated reference)"
    fi
}

# fixture scripts (guest /tmp via --tmp / proot -b)
printf '#!/bin/sh\necho "subst: $(uname -m)"\n' >"$TO/s1.sh"
printf '#!/bin/sh -e\necho optarg-ok\n' >"$TO/s2.sh"
printf '#!/tmp/s3.sh\n' >"$TO/s3.sh"
chmod +x "$TO"/s*.sh

o1=$(mktemp); r1=$(mktemp)

# ── 1. command substitution (the park/re-execute read path) ───────
run_ours "$BB" sh -c 'X=$(uname -m); echo "got:$X"' >"$o1"; orc=$?
run_ref sh -c 'X=$(uname -m); echo "got:$X"' >"$r1"; rrc=$?
check cmdsubst "$o1" "$r1" "$orc" "$rrc"

# ── 2. shebang execve: basic, optional arg, recursion ─────────────
run_ours "$BB" sh -c 'exec /tmp/s1.sh' >"$o1"; orc=$?
run_ref sh -c 'exec /tmp/s1.sh' >"$r1"; rrc=$?
check shebang-basic "$o1" "$r1" "$orc" "$rrc"

run_ours "$BB" sh -c 'exec /tmp/s2.sh' >"$o1"; orc=$?
run_ref sh -c 'exec /tmp/s2.sh' >"$r1"; rrc=$?
check shebang-optarg "$o1" "$r1" "$orc" "$rrc"

run_ours "$BB" sh -c 'exec /tmp/s3.sh' >"$o1" 2>&1; orc=$?
run_ref sh -c 'exec /tmp/s3.sh' >"$r1" 2>&1; rrc=$?
check shebang-recursion "$o1" "$r1" "$orc" "$rrc"

# ── 3. --home: env rewrite + read/write round-trip ─────────────────
run_ours "$BB" sh -c 'echo "HOME=$HOME"' >"$o1"; orc=$?
run_ref sh -c 'echo "HOME=$HOME"' >"$r1"; rrc=$?
check home-env "$o1" "$r1" "$orc" "$rrc"

run_ours "$BB" sh -c 'echo hello > $HOME/f.txt; cat $HOME/f.txt' >"$o1"; orc=$?
run_ref sh -c 'echo hello > $HOME/f.txt; cat $HOME/f.txt' >"$r1"; rrc=$?
check home-rw "$o1" "$r1" "$orc" "$rrc"
if [ "$(cat "$HO/f.txt" 2>/dev/null)" != "hello" ]; then
    echo "FAIL home-rw: host file $HO/f.txt missing or wrong content" >&2
    fail=1
fi
if [ "$(cat "$HOREF/f.txt" 2>/dev/null)" != "hello" ]; then
    echo "FAIL home-rw: reference host file missing or wrong content" >&2
    fail=1
fi

# ── 4. --home confinement (ours only; qemu-user does not confine) ──
# a shell whose redirection is refused ends with 1; a timeout or a crash is
# no refusal
run_ours "$BB" sh -c 'echo x > /etc/evil' >"$o1" 2>&1; orc=$?
if [ "$orc" != 1 ] || [ -e "$ROOT/etc/evil" ]; then
    echo "FAIL home-confine: write to read-only root not refused, rc=$orc" >&2
    fail=1
else
    echo "PASS home-confine-root (write to /etc refused, rc=$orc)"
fi
run_ours "$BB" sh -c 'echo x > $HOME/../../evil' >"$o1" 2>&1; orc=$?
if [ "$orc" != 1 ] || [ -e "$(dirname "$HO")/evil" ]; then
    echo "FAIL home-confine: \$HOME/../.. escape not refused, rc=$orc" >&2
    fail=1
else
    echo "PASS home-confine-escape (\$HOME/../.. refused, rc=$orc)"
fi
# symlink escape: a link inside the home area pointing outside
ln -s /etc "$HO/linkout" 2>/dev/null
run_ours "$BB" sh -c 'echo x > $HOME/linkout/evil2' >"$o1" 2>&1; orc=$?
if [ "$orc" != 1 ] || [ -e "$ROOT/etc/evil2" ]; then
    echo "FAIL home-confine: symlink escape not refused, rc=$orc" >&2
    fail=1
else
    echo "PASS home-confine-symlink (link-out refused, rc=$orc)"
fi
rm -f "$HO/linkout"
# without --home the guest has no home area at all
out=$(timeout 60 env -i PATH="/usr/bin:/bin" HOME=/tmp \
    "$EMU" --root "$ROOT" "$BB" sh -c 'echo x > /home/guest/f.txt' 2>&1)
rc=$?
if [ "$rc" != 1 ]; then
    echo "FAIL home-confine: write to /home/guest without --home not refused, rc=$rc" >&2
    fail=1
else
    echo "PASS home-confine-unset (no --home: write refused, rc=$rc)"
fi

# ── 5. the toolchain wrapper chain: nurl --version via the sh wrapper ──
run_ours "$BB" sh /nurl/bin/nurl --version >"$o1"; orc=$?
run_ref sh /nurl/bin/nurl --version >"$r1"; rrc=$?
check wrapper-nurl-version "$o1" "$r1" "$orc" "$rrc"
if ! cmp -s "$o1" tests/expected/nurl_version.stdout; then
    echo "FAIL wrapper-nurl-version: output differs from committed tests/expected/nurl_version.stdout" >&2
    fail=1
fi

rm -rf "$HO" "$HOREF" "$TO" "$o1" "$r1"

if [ "$fail" = 0 ]; then
    echo "home.sh: ALL PASS"
else
    echo "home.sh: FAIL" >&2
fi
exit "$fail"
