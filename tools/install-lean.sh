#!/bin/sh
# tools/install-lean.sh — the Lean release formal/lean-toolchain names, on a CI
# runner: Linux x86-64 and AArch64, Windows x86-64 (Git Bash).
#
# The certificates are only as trusted as the Lean that checks them, so this is
# the release archive itself, checked against the digest its publisher lists
# (GitHub's asset digest); no elan. Bumping formal/lean-toolchain means bumping
# the four lines below and formal.yml's own step.
#
# Only `lake` and `lean` go on PATH: the archive's bin/ also has its own clang,
# which must not stand in for the toolchain's when build.sh compiles the
# runtime. (Windows: its bin/ whole, for the DLLs beside them. Install it after
# build.bat has run: that clang lacks mingw's headers.)
set -eu
VERSION=4.35.0
SHA256_LINUX_X64=7289597a44543246c9227b8cae501767e095ce17f6d448b95fc4a8dc97268f6d
SHA256_LINUX_ARM64=c8f0f8a3920e839718b1343e6781fd80a3e9b1024fbcd7078eb30f54e806b028
SHA256_WINDOWS_X64=5fc033e93e1a7bc59c5ebf311103d2c9cd18d4b3eddda4ffa3414e8adb0ef79e

cd "$(dirname "$0")/.."
[ -n "${GITHUB_PATH:-}" ] || { echo "install-lean.sh: for a CI runner (GITHUB_PATH is not set)" >&2; exit 1; }
want="leanprover/lean4:v$VERSION"
have="$(tr -d '[:space:]' < formal/lean-toolchain)"
if [ "$have" != "$want" ]; then
    echo "formal/lean-toolchain says $have; tools/install-lean.sh pins $want: update VERSION and its digests" >&2
    exit 1
fi
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64)              name="lean-$VERSION-linux";         ext=tar.zst; sha="$SHA256_LINUX_X64" ;;
    Linux-aarch64)             name="lean-$VERSION-linux_aarch64"; ext=tar.zst; sha="$SHA256_LINUX_ARM64" ;;
    MINGW*-x86_64|MSYS*-x86_64) name="lean-$VERSION-windows";      ext=zip;     sha="$SHA256_WINDOWS_X64" ;;
    *) echo "install-lean.sh: no Lean release pinned for $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac
tmp="${RUNNER_TEMP:-/tmp}"
[ "$ext" = tar.zst ] || tmp="$(cygpath -u "$tmp")"
archive="$tmp/lean.$ext"
curl -fsSL --retry 8 --retry-max-time 300 --retry-all-errors -o "$archive" \
    "https://github.com/leanprover/lean4/releases/download/v$VERSION/$name.$ext"
echo "$sha  $archive" | sha256sum -c -
if [ "$ext" = zip ]; then
    # (Windows' own bsdtar reads a zip; Git Bash's GNU tar does not, and some
    # runner images have no unzip on its PATH, AGORA-1208)
    mkdir -p "$tmp/lean"
    "$(cygpath -u "$SYSTEMROOT")/System32/tar.exe" -xf "$(cygpath -w "$archive")" -C "$(cygpath -w "$tmp/lean")"
    cygpath -w "$tmp/lean/$name/bin" >> "$GITHUB_PATH"
else
    mkdir -p "$HOME/lean" "$HOME/leanbin"
    tar --zstd -xf "$archive" -C "$HOME/lean"
    for t in lake lean; do
        printf '#!/bin/sh\nexec "%s" "$@"\n' "$HOME/lean/$name/bin/$t" > "$HOME/leanbin/$t"
        chmod +x "$HOME/leanbin/$t"
    done
    echo "$HOME/leanbin" >> "$GITHUB_PATH"
fi
rm -f "$archive"
