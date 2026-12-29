#!/bin/sh
# tools/install-oha.sh [DIR] — oha, the load generator of the HTTP benchmarks,
# into DIR (default ~/.cargo/bin, where bench/run_http.sh and its siblings look).
#
# The project's own release binary, pinned by version and by content. `cargo
# install oha` built the same version for minutes, and told of each crate in its
# lock file that has been yanked since. The reports name the version: a bump is
# the two lines below, and starts their numbers anew.
set -eu
VERSION=1.8.0
SHA256=1875be6f81b5e6f5a1728e54f20f6404c52582fa683489820b1664e2f53bc571
dir="${1:-$HOME/.cargo/bin}"
[ "$(uname -s)-$(uname -m)" = Linux-x86_64 ] || {
    echo "install-oha.sh: the pinned binary is for x86-64 Linux; elsewhere: cargo install oha --version $VERSION --locked" >&2
    exit 1
}
mkdir -p "$dir"
tmp="$(mktemp "$dir/.oha.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
curl --proto '=https' --tlsv1.2 -fsSL --retry 8 --retry-max-time 300 --retry-all-errors -o "$tmp" \
    "https://github.com/hatoo/oha/releases/download/v$VERSION/oha-linux-amd64"
echo "$SHA256  $tmp" | sha256sum -c - > /dev/null
chmod 755 "$tmp"
mv "$tmp" "$dir/oha"
"$dir/oha" --version
