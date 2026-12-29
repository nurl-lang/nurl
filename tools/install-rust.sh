#!/bin/sh
# tools/install-rust.sh [TARGET…] — current stable Rust on a CI runner, and the
# standard library of each further TARGET (wasm32-wasip1).
#
# rustup-init is pinned by version and checksum, from the archive URL: `curl
# https://sh.rustup.rs | sh` pipes whatever that endpoint serves into a shell.
# The TOOLCHAIN stays `stable` on purpose: the point of the benchmarks' Rust
# column is what current stable Rust does, and each run records the version.
#
# For a runner, whose image has a Rust of its own: that one is deleted first.
# rustup would say at each install that it found it, and leave its extra
# components in. cargo's own directory, with its caches, stays.
set -eu
VERSION=1.29.1
SHA256=dda7234360b7f578ca8b0ddcb80145646fa61a67c1720a5abc7051b35c9fcb71
[ -n "${GITHUB_ACTIONS:-}" ] || { echo "install-rust.sh: deletes ~/.rustup; for a CI runner only" >&2; exit 1; }
rm -rf "$HOME/.rustup"
init="$(mktemp)"
trap 'rm -f "$init"' EXIT
curl --proto '=https' --tlsv1.2 -fsSL --retry 8 --retry-max-time 300 --retry-all-errors -o "$init" \
    "https://static.rust-lang.org/rustup/archive/$VERSION/x86_64-unknown-linux-gnu/rustup-init"
echo "$SHA256  $init" | sha256sum -c - > /dev/null
chmod +x "$init"
# (its name tells rustup-init what to be)
mv "$init" "$init-rustup-init"
init="$init-rustup-init"
"$init" -y --default-toolchain stable --profile minimal
echo "$HOME/.cargo/bin" >> "$GITHUB_PATH"
for target; do "$HOME/.cargo/bin/rustup" target add "$target"; done
