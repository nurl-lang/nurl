#!/usr/bin/env bash
# tools/ci_toolchain.sh pack FILE | unpack FILE — the toolchain one CI job built,
# for the other jobs of the same run.
#
# Twenty jobs of a run need the same compiler, and each took two minutes to
# build it. One builds it now, and they take its products: everything git
# ignores under build/ and stdlib/, the generated probe table and the `nurlc`
# at the root, without the stages and the logs. Five megabytes.
#
# The archive names the tree it was built from (the commit's tree id), and
# `unpack` refuses it over any other. Unpacked files get the time of now: they
# are newer than the sources the checkout has just written, and nurl.sh builds
# a runtime again that is older than its source.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[ $# = 2 ] || { echo "usage: $0 pack|unpack FILE" >&2; exit 2; }
tree="$(git -c safe.directory='*' rev-parse 'HEAD^{tree}')"
case "$1" in
    pack)
        [ -x build/nurlc ] || { echo "ci_toolchain: no build/nurlc: run ./build.sh first" >&2; exit 1; }
        echo "$tree" > build/toolchain.tree
        git -c safe.directory='*' ls-files -z --others --ignored --exclude-standard -- build stdlib formal/corpus nurlc \
            | grep -zvE '^build/logs/|^build/nurlc_(self|lastgood)|^build/nurlc?[a-z]*\.ll$' \
            | tar --null -T - --zstd -cf "$2"
        echo "ci_toolchain: packed $(tar --zstd -tf "$2" | wc -l) files, $(( $(wc -c < "$2") / 1024 )) KB, tree $tree" ;;
    unpack)
        got="$(tar --zstd -xOf "$2" build/toolchain.tree)"
        [ "$got" = "$tree" ] || { echo "ci_toolchain: $2 was built from tree $got, and this is $tree" >&2; exit 1; }
        tar --zstd -xmf "$2"
        ./build/nurlc --version ;;
    *) echo "usage: $0 pack|unpack FILE" >&2; exit 2 ;;
esac
