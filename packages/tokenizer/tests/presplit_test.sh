#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  packages/tokenizer — the byte-level BPE pre-split against the regexes
#  it implements, run by Python's `regex` module (the engine Hugging Face's
#  tokenizers and llama.cpp's reference scripts follow):
#
#    qwen2   (?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?\p{L}+|\p{N}
#            | ?[^\s\p{L}\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+
#    llama3  qwen2's with \p{N}{1,3}
#    qwen35  qwen2's with [\p{L}\p{M}] for \p{L}
#    tekken  Mistral's: words split by case, a digit at a time
#    tekken-num3  … digits in threes from the right
#    gpt4o   tekken's words, each with a contraction after it; digits in
#            threes from the left
#    gpt2    's|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+
#            |\s+(?!\S)|\s+
#
#  No download: the lines are below. A letter run may open with one
#  character that is no letter, digit or newline, of any width: a CJK
#  comma (3 bytes in UTF-8) as well as a space or `(`.
#
#  Run from the package dir:  ./tests/presplit_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

if ! python3 -c 'import regex' >/dev/null 2>&1; then
    echo "  SKIP (needs python3 with the 'regex' module)"
    exit 0
fi

WORK="$(mktemp -d -t tokenizer-presplit.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

cat > "$WORK/lines.txt" <<'EOF'
你好，世界！今天天气真好。
日本語、テスト。「引用」です
«Bonjour», dit-il — ¿qué tal?
(paren) [brackets] {braces}
It's John's, isn't IT?
The year 2025 had 365 days; 1234567 in all
  two  spaces and	a tab
café naïve ë combining
emoji 😀🎉 ok — 𝔘𝔫𝔦𝔠𝔬𝔡𝔢
x = f(42) + 3.14159;
We'll y'all'd've HTTPServer's DON'T isn'T 'tis 's x'sy éclair's 漢字's
a'ſ b'ſt 'ſ
camelCase HTTPServer iPhone XMLHttpRequest ABC aBC Ab A b
中A文 中ABC, 日本Go言語 ЖизньМОЯ ǅungla Ǆ ʰʱ
path/to/file.txt // comment /* x */ a/b
́x ẍ A̧B ·́y
1 12 123 1234 12345 1234567890 ٣٤٥٦ ½²³⁴
 x　　y z ends in two  
EOF
# (and random lines over the characters the rules tell apart)
python3 - >> "$WORK/lines.txt" <<'PYEOF'
import random
random.seed(1480)
al = "aabcABCéÉß中文あʰǅ\u0301\u0327 \t\u3000\u00a0" + "0123456٣½" + "'.,/-_()\u201c\u20ac😀"
for _ in range(400):
    print("".join(random.choice(al) for _ in range(random.randint(1, 24))))
PYEOF

echo "[1/2] build tests/presplit_check.nu"
if ! $NURL tests/presplit_check.nu "$WORK/pc" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: build"; tail -6 "$WORK/build.err"; exit 1
fi

echo "[2/2] each line's pre-tokens against the regexes"
"$WORK/pc" "$WORK/lines.txt" > "$WORK/ours.txt" || { echo "FAIL: presplit_check exited $?"; exit 1; }
python3 - "$WORK/lines.txt" "$WORK/ours.txt" <<'PYEOF'
import sys, regex
base = r"(?i:'s|'t|'re|'ve|'m|'ll|'d)|[^\r\n\p{L}\p{N}]?WORD+|NUM| ?[^\s\p{L}MARKS\p{N}]+[\r\n]*|\s*[\r\n]+|\s+(?!\S)|\s+"
pats = [
    regex.compile(base.replace("WORD", r"\p{L}").replace("NUM", r"\p{N}").replace("MARKS", "")),
    regex.compile(base.replace("WORD", r"\p{L}").replace("NUM", r"\p{N}{1,3}").replace("MARKS", "")),
    regex.compile(base.replace("WORD", r"[\p{L}\p{M}]").replace("NUM", r"\p{N}").replace("MARKS", r"\p{M}")),
]
U, L = r"[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]", r"[\p{Ll}\p{Lm}\p{Lo}\p{M}]"
tekken = r"[^\r\n\p{L}\p{N}]?" + U + "*" + L + r"+|[^\r\n\p{L}\p{N}]?" + U + "+" + L + r"*|NUM| ?[^\s\p{L}\p{N}]+[\r\n/]*|\s*[\r\n]+|\s+(?!\S)|\s+"
pats += [
    regex.compile(tekken.replace("NUM", r"\p{N}")),
    regex.compile(tekken.replace("NUM", r"\p{N}{1,3}(?=(?:\p{N}{3})*(?!\p{N}))|\p{N}{1,2}")),
]
C = r"(?i:'s|'t|'re|'ve|'m|'ll|'d)?"
pats.append(regex.compile(r"[^\r\n\p{L}\p{N}]?" + U + "*" + L + "+" + C + r"|[^\r\n\p{L}\p{N}]?" + U + "+" + L + "*" + C + r"|\p{N}{1,3}| ?[^\s\p{L}\p{N}]+[\r\n/]*|\s*[\r\n]+|\s+(?!\S)|\s+"))
pats.append(regex.compile(r"'s|'t|'re|'ve|'m|'ll|'d| ?\p{L}+| ?\p{N}+| ?[^\s\p{L}\p{N}]+|\s+(?!\S)|\s+"))
names = ["qwen2", "llama3", "qwen35", "tekken", "tekken-num3", "gpt4o", "gpt2"]
NP = len(pats)
lines = [l for l in open(sys.argv[1], encoding="utf-8").read().split("\n") if l]
ours = open(sys.argv[2], encoding="utf-8").read().split("\n")
bad = 0
for i, l in enumerate(lines):
    got = ours[NP * i:NP * i + NP]
    for j, p in enumerate(pats):
        want = "|".join(p.findall(l))
        have = got[j] if j < len(got) else None
        if have != want:
            bad += 1
            print("  FAIL %s: %r" % (names[j], l))
            print("        ours: %r" % have)
            print("        want: %r" % want)
n = len(lines) * len(pats)
print("  %s %d of %d splits as the regexes do" % ("PASS" if bad == 0 else "FAIL", n - bad, n))
sys.exit(1 if bad else 0)
PYEOF
