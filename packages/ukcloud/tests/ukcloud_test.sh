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
# A minimal x86-64 ELF header is enough to pass the local check.
printf '\x7fELF\x02\x01\x01\x00\x00\x00\x00\x00\x00\x00\x00\x00\x02\x00\x3e\x00' > "$W/fake.elf"
head -c 64 /dev/zero >> "$W/fake.elf"

check "help"                    0 "deploy IMAGE.elf NAME"   "$U" --help
check "no token"                2 "UKC_TOKEN"               env -u UKC_TOKEN -u UNIKRAFT_API_TOKEN "$U" ls
export UKC_TOKEN=offline-test-token
check "unknown command"         2 "unknown command"         "$U" frobnicate
check "push: wrong arity"       2 "push IMAGE.elf"          "$U" push "$W/text"
check "push: not an ELF"        2 "not an x86-64 ELF"       "$U" push "$W/text" demo
check "deploy: not an ELF"      2 "not an x86-64 ELF"       "$U" deploy "$W/text" demo
check "deploy: bad name"        2 "instance name"           "$U" deploy "$W/fake.elf" "Bad Name"
check "deploy: --port shape"    2 "PUBLIC:GUEST"            "$U" deploy "$W/fake.elf" demo --port 443
check "deploy: --port range"    2 "1-65535"                 "$U" deploy "$W/fake.elf" demo --port 443:70000
check "deploy: --env shape"     2 "K=V"                     "$U" deploy "$W/fake.elf" demo --env NOEQUALS
check "logs: wrong arity"       2 "logs NAME"               "$U" logs
exit $fail
