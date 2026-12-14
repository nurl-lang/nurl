#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/ukcloud_test.sh — the ukcloud CLI, offline.
#
#  Everything that must be refused is refused before a byte goes over
#  the network: no token, a file that is not an x86-64 ELF kernel, a
#  name the registry would not take, a malformed --port or --env. The
#  network half — push, deploy, logs, rm, rmi against the platform — is
#  packages/nproxy/tests/unikraft_cloud_test.sh (opt-in, needs a token).
#
#  Run from the package dir:  ./tests/ukcloud_test.sh
#  Env: NURL (build driver; defaults to ../../nurl.sh in a checkout)
# ============================================================
set -u
cd "$(dirname "$0")/.."
NURL="${NURL:-../../nurl.sh}"
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
fail=0
check() { # name want-rc want-substring cmd...
    local name="$1" want="$2" sub="$3"; shift 3
    out=$("$@" 2>&1); rc=$?
    if [ "$rc" = "$want" ] && { [ -z "$sub" ] || printf '%s' "$out" | grep -qF -- "$sub"; }; then
        echo "ok   $name"
    else
        echo "FAIL $name: rc=$rc want $want; output: $out"; fail=1
    fi
}
"$NURL" src/main.nu "$W/ukcloud" > "$W/build.log" 2>&1 || { tail -5 "$W/build.log"; echo "FAIL build"; exit 1; }
U="$W/ukcloud"
printf 'not a kernel\n' > "$W/text"
# The smallest file the local check takes: an x86-64 ET_EXEC ELF header,
# one PT_NOTE program header, and the Xen PVH entry note it points at
# (owner "Xen", type 18) — the note the platform boots by.
{
    printf '\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00'   # e_ident
    printf '\x02\x00\x3e\x00\x01\x00\x00\x00'                              # ET_EXEC, x86-64, v1
    printf '\x00\x00\x00\x00\x00\x00\x00\x00'                              # e_entry
    printf '\x40\x00\x00\x00\x00\x00\x00\x00'                              # e_phoff = 64
    printf '\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00'          # e_shoff, e_flags
    printf '\x40\x00\x38\x00\x01\x00\x00\x00\x00\x00\x00\x00'          # ehsize, phentsize 56, phnum 1
    printf '\x04\x00\x00\x00\x04\x00\x00\x00'                              # PT_NOTE, R
    printf '\x78\x00\x00\x00\x00\x00\x00\x00'                              # p_offset = 120
    printf '\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00\x00'  # vaddr, paddr
    printf '\x14\x00\x00\x00\x00\x00\x00\x00\x14\x00\x00\x00\x00\x00\x00\x00'  # filesz, memsz = 20
    printf '\x04\x00\x00\x00\x00\x00\x00\x00'                              # p_align
    printf '\x04\x00\x00\x00\x04\x00\x00\x00\x12\x00\x00\x00Xen\x00\x00\x00\x10\x00'  # the note
} > "$W/fake.elf"
# The same header with no program headers at all: an ELF, not a kernel.
head -c 64 "$W/fake.elf" > "$W/bare.elf"
printf '\x00\x00' | dd of="$W/bare.elf" bs=1 seek=56 conv=notrunc 2>/dev/null   # e_phnum = 0

check "help"                    0 "deploy IMAGE.elf NAME"   "$U" --help
check "no token"                2 "UKC_TOKEN"               env -u UKC_TOKEN -u UNIKRAFT_API_TOKEN "$U" ls
export UKC_TOKEN=offline-test-token
check "unknown command"         2 "unknown command"         "$U" frobnicate
check "push: wrong arity"       2 "push IMAGE.elf"          "$U" push "$W/text"
check "push: not an ELF"        2 "PVH kernel image"       "$U" push "$W/text" demo
check "deploy: not an ELF"      2 "PVH kernel image"       "$U" deploy "$W/text" demo
check "deploy: bad name"        2 "instance name"           "$U" deploy "$W/fake.elf" "Bad Name"
check "push: header-only ELF"   2 "PVH"                     "$U" push "$W/bare.elf" demo
check "deploy: --memory shape"  2 "--memory"                "$U" deploy "$W/fake.elf" demo --memory 128x
check "deploy: --timeout shape" 2 "--timeout"               "$U" deploy "$W/fake.elf" demo --timeout abc
check "deploy: --env empty key" 2 "non-empty K"             "$U" deploy "$W/fake.elf" demo --env =x
check "deploy: --port triple"   2 "PUBLIC:GUEST"            "$U" deploy "$W/fake.elf" demo --port 443:8080:9
check "ls: extra operand"       2 "no operands"             "$U" ls extra
check "deploy: --port shape"    2 "PUBLIC:GUEST"            "$U" deploy "$W/fake.elf" demo --port 443
check "deploy: --port range"    2 "1-65535"                 "$U" deploy "$W/fake.elf" demo --port 443:70000
check "deploy: --env shape"     2 "K=V"                     "$U" deploy "$W/fake.elf" demo --env NOEQUALS
check "logs: wrong arity"       2 "logs NAME"               "$U" logs
exit $fail
