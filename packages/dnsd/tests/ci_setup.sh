#!/usr/bin/env bash
# ci_setup.sh: from a fresh Ubuntu 24.04 machine and a checkout of the
# repository to all that tests/certify_test.sh and `nurl verify` need: clang,
# Lean, the checker's proofs built, the toolchain and build/nurl-cert. It
# installs system packages (sudo) and Lean under $HOME. An up-to-date
# formal/.lake is used, not built again.
set -euo pipefail
ROOT="$(CDPATH= cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT"

sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends \
    pkg-config zstd python3-pip \
    libcurl4-openssl-dev libssl-dev libsqlite3-dev libpq-dev zlib1g-dev libzstd-dev
sudo ./tools/install-llvm.sh --link /usr/local/bin
clang --version

# The release formal/lean-toolchain names, pinned by content: bumping one
# means bumping the other.
LEAN_VERSION="4.35.0"
LEAN_SHA256="7289597a44543246c9227b8cae501767e095ce17f6d448b95fc4a8dc97268f6d"
have="$(tr -d '[:space:]' < formal/lean-toolchain)"
if [ "$have" != "leanprover/lean4:v$LEAN_VERSION" ]; then
    echo "ci_setup.sh: formal/lean-toolchain says $have; this script pins v$LEAN_VERSION: update LEAN_VERSION and LEAN_SHA256" >&2
    exit 1
fi
curl -fsSL --retry 5 --retry-delay 5 -o /tmp/lean.tar.zst \
    "https://github.com/leanprover/lean4/releases/download/v$LEAN_VERSION/lean-$LEAN_VERSION-linux.tar.zst"
echo "$LEAN_SHA256  /tmp/lean.tar.zst" | sha256sum -c -
mkdir -p "$HOME/lean" "$HOME/leanbin"
tar --zstd -xf /tmp/lean.tar.zst -C "$HOME/lean"
rm /tmp/lean.tar.zst
for t in lake lean; do
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$HOME/lean/lean-$LEAN_VERSION-linux/bin/$t" > "$HOME/leanbin/$t"
    chmod +x "$HOME/leanbin/$t"
done
export PATH="$HOME/leanbin:$PATH"
[ -z "${GITHUB_PATH:-}" ] || echo "$HOME/leanbin" >> "$GITHUB_PATH"

tools/formal_cache_prune.sh
(cd formal && lake build K C.Cert C.Cert3 C.Elab C.Complete C.Complete3 C.Caps C.Caps3 D.Drops D.Path D.Rename D.EmbCert)
./build.sh --no-tests
(cd packages/nurl-cert && NURL_STDLIB="$ROOT" ../../nurl.sh src/main.nu ../../build/nurl-cert)
