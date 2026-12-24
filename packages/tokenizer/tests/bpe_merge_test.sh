#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  packages/tokenizer — the BPE merge (byte-level and gemma4's) against its
#  definition, on every word of up to seven letters out of four, and one word
#  of 400,000 letters (AGORA-1419): tests/bpe_merge_check.nu says how. No
#  download, and no clock: a merge that goes over the word again for every join
#  would not come back from the long one.
#
#  Run from the package dir:  ./tests/bpe_merge_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t tokenizer-merge.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

if ! $NURL tests/bpe_merge_check.nu "$WORK/check" > /dev/null 2> "$WORK/err"; then
    echo "  FAIL bpe_merge_check.nu does not build"; cat "$WORK/err"; exit 1
fi
cat > "$WORK/want" <<'EOF'
byte-level: 0 wrong
gemma4: 0 wrong
a long word: 50000 ids, the last 12
EOF
if timeout 300 "$WORK/check" > "$WORK/got" && diff "$WORK/want" "$WORK/got"; then
    echo "  PASS the BPE merge is its definition, and a word of 400,000 letters is one"
else
    echo "  FAIL"; exit 1
fi
