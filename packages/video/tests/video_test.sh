#!/bin/sh
# ============================================================
#  packages/video — test suite
#
#  Run from the package dir:  ./tests/video_test.sh
#
#  What is asserted: the parts (tests/units.nu); the packets and frames of
#  the clips in tests/data against what is recorded beside them; the
#  packets against ffprobe's, and every way to pick frames against a full
#  decode; the CLI's files; and that malformed input is an error, never a
#  crash: a list of bad files, then a run of the
#  fuzzer with the sanitizers on. VIDEO_FUZZ_ROUNDS and VIDEO_FUZZ_SEED make
#  that longer and different, VIDEO_FUZZ_KEEP=<dir> keeps what it finds.
#
#  The clips need nothing installed. More are made with Pillow and ffmpeg
#  where those are.
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

if [ -n "${PY:-}" ]; then :;
elif command -v python3 >/dev/null 2>&1; then PY="python3";
else PY=""; fi

WORK="$(mktemp -d -t video.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
PASS=0; FAIL=0; SKIP=0
ok()   { echo "  PASS $1"; PASS=$((PASS+1)); }
bad()  { echo "  FAIL $1"; FAIL=$((FAIL+1)); }
skip() { echo "  SKIP $1"; SKIP=$((SKIP+1)); }

# The dependency as an installed package has it.
[ -e deps/image ] || { mkdir -p deps && ln -s ../../image deps/image; }

echo "[1/9] everything builds"
for p in src/main.nu:video tests/units.nu:units tests/dump.nu:dump; do
    if ! $NURL "${p%%:*}" "$WORK/${p##*:}" >/dev/null 2>"$WORK/build.err"; then
        bad "${p%%:*}"; tail -6 "$WORK/build.err"
        echo; echo "$PASS passed, $FAIL failed, $SKIP skipped"; exit 1
    fi
done
ok "built"

echo "[2/9] --version agrees with nurl.toml"
manifest=$(sed -n 's/^version = "\(.*\)"/\1/p' nurl.toml | head -1)
got=$("$WORK/video" --version)
if [ "$got" = "video $manifest" ]; then
    ok "version $manifest"
else
    bad "--version says '$got', manifest says '$manifest'"
fi

echo "[3/9] MJPEG AVI: probe, fps stride, re-extraction replaces"
if [ -z "$PY" ] || ! "$PY" -c "import PIL" 2>/dev/null; then
    skip "needs a python with Pillow"
else
    "$PY" tests/make_avi.py "$WORK/walk.avi" 12 synth:6 >/dev/null 2>&1
    vf=0
    "$WORK/video" probe "$WORK/walk.avi" > "$WORK/probe.txt" 2>&1 \
        || { bad "probe failed"; cat "$WORK/probe.txt"; vf=1; }
    grep -q "^fps        12" "$WORK/probe.txt" \
        || { bad "probe did not report 12 fps"; head -3 "$WORK/probe.txt"; vf=1; }
    # 12 fps at --fps 6 = every 2nd of 6 frames = 3
    "$WORK/video" frames "$WORK/walk.avi" --fps 6 > "$WORK/vid.txt" 2>&1 \
        || { bad "frames --fps 6 failed"; cat "$WORK/vid.txt"; vf=1; }
    n=$(ls "$WORK"/walk_frames/*.jpg 2>/dev/null | wc -l)
    [ "$n" = "3" ] || { bad "--fps 6 of a 12 fps video: expected 3 frames, found $n"; vf=1; }
    # full rate replaces, never mixes
    "$WORK/video" frames "$WORK/walk.avi" --fps 12 -q >/dev/null 2>&1
    n=$(ls "$WORK"/walk_frames/*.jpg 2>/dev/null | wc -l)
    [ "$n" = "6" ] || { bad "re-extraction left $n files, expected exactly 6"; vf=1; }
    # the frames must be JPEGs (magic FF D8)
    m=$(head -c 2 "$WORK/walk_frames/000000.jpg" | od -An -tu1 | tr -s " ")
    [ "$m" = " 255 216" ] || { bad "extracted frame is not a JPEG ($m)"; vf=1; }
    # --out lands them where told, and the bare-file shorthand works
    "$WORK/video" frames "$WORK/walk.avi" --fps 12 --out "$WORK/elsewhere" -q >/dev/null 2>&1
    n=$(ls "$WORK"/elsewhere/*.jpg 2>/dev/null | wc -l)
    [ "$n" = "6" ] || { bad "--out: expected 6 frames in elsewhere/, found $n"; vf=1; }
    [ "$vf" -eq 0 ] && ok "probe right, stride right, re-extraction replaces, --out lands"
fi

echo "[4/9] malformed input is an error, not a crash"
vf=0
printf 'RIFF\x04\x00\x00\x00AVI ' > "$WORK/trunc.avi"
"$WORK/video" frames "$WORK/trunc.avi" > "$WORK/trunc.txt" 2>&1
rc=$?
# no video stream: the parser must say so (or hand off to ffmpeg, which
# then fails cleanly) — anything but a crash
[ "$rc" = "1" ] || { bad "truncated AVI: expected exit 1, got $rc"; head -3 "$WORK/trunc.txt"; vf=1; }
head -c 65536 /dev/urandom > "$WORK/noise.avi" 2>/dev/null
"$WORK/video" frames "$WORK/noise.avi" >/dev/null 2>&1
rc=$?
[ "$rc" = "1" ] || { bad "random bytes: expected exit 1, got $rc"; vf=1; }
"$WORK/video" frames "$WORK/absent.avi" > "$WORK/absent.txt" 2>&1
rc=$?
grep -q "no such file" "$WORK/absent.txt" && [ "$rc" = "1" ] \
    || { bad "a missing file should say 'no such file' and exit 1"; vf=1; }
[ "$vf" -eq 0 ] && ok "truncated, random and missing inputs all fail cleanly"

echo "[5/9] non-AVI containers go to ffmpeg — or say what to do"
: > "$WORK/clip.mp4"
"$WORK/video" frames "$WORK/clip.mp4" > "$WORK/mp4.txt" 2>&1
rc=$?
if command -v ffmpeg >/dev/null 2>&1; then
    # an empty mp4 is not a video; ffmpeg must fail and be quoted
    if [ "$rc" = "1" ] && grep -q "ffmpeg" "$WORK/mp4.txt"; then
        ok "ffmpeg ran and its failure was reported"
    else
        bad "empty mp4 with ffmpeg on PATH: expected a quoted ffmpeg failure"
        head -3 "$WORK/mp4.txt"
    fi
else
    if [ "$rc" = "1" ] && grep -q "needs ffmpeg" "$WORK/mp4.txt"; then
        ok "without ffmpeg the error says what to install"
    else
        bad "expected the install-ffmpeg message"; head -3 "$WORK/mp4.txt"
    fi
fi

echo "[6/9] times, index, reading, frames"
if "$WORK/units" > "$WORK/units.txt"; then ok "$(grep -c '^  ok' "$WORK/units.txt") checks"; else
    bad "tests/units.nu"; grep FAIL "$WORK/units.txt"
fi

echo "[7/9] the clips in tests/data"
CLIPS=""
vf=0; n=0
for c in tests/data/*; do
    case "$c" in *.txt) continue ;; esac
    CLIPS="$CLIPS $c"; n=$((n+1))
    { "$WORK/dump" packets "$c"; "$WORK/dump" frames "$c"; } > "$WORK/got.txt" 2>&1
    cmp -s "$WORK/got.txt" "$c.txt" || { bad "$c"; diff "$c.txt" "$WORK/got.txt" | head -5; vf=1; }
done
[ "$vf" -eq 0 ] && ok "$n clips give the packets and frames recorded for them"

echo "[8/9] packets against ffprobe, selections against a full decode"
MADE=""
[ -f "$WORK/walk.avi" ] && MADE="$WORK/walk.avi"
if command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1; then
    clip() { # name, then ffmpeg's output options
        n="$WORK/$1"; shift
        ffmpeg -nostdin -loglevel error -y -f lavfi -i testsrc2=s=160x96:r=25:d=3 \
            -f lavfi -i sine=f=440:r=8000:d=3 "$@" "$n" && MADE="$MADE $n"
    }
    clip pcm.avi -c:v mjpeg -c:a pcm_s16le
    clip mp3.avi -c:v mjpeg -c:a libmp3lame
    clip ntsc.avi -r 30000/1001 -pix_fmt yuvj422p -c:v mjpeg -c:a ac3 -ar 32000
    clip h264.avi -c:v libx264 -bf 2 -g 20 -c:a libmp3lame
fi
if [ -n "$PY" ] && command -v ffprobe >/dev/null 2>&1; then
    if "$PY" tests/packets_vs_ffprobe.py "$WORK/dump" $CLIPS $MADE > "$WORK/packets.txt"; then
        ok "packets of $(grep -c '^same' "$WORK/packets.txt") files are ffprobe's"
    else bad "packets differ"; grep DIFF "$WORK/packets.txt"; fi
else skip "needs python and ffprobe"; fi
if [ -n "$PY" ]; then
    DECODED=""
    for c in $CLIPS $MADE; do case $c in *h264.avi) ;; *) DECODED="$DECODED $c" ;; esac; done
    if "$PY" tests/selection.py "$WORK/dump" $DECODED > "$WORK/selection.txt"; then
        ok "seek, at and spread give the frames of a full decode ($(grep -c '^ok' "$WORK/selection.txt") files)"
    else bad "selection"; cat "$WORK/selection.txt"; fi
else skip "needs python"; fi

echo "[9/9] damaged files, under the sanitizers"
mkdir -p "$WORK/keep"
if ! NURL_SAN=1 $NURL tests/fuzz.nu "$WORK/fuzz_san" >/dev/null 2>"$WORK/build.err"; then
    bad "tests/fuzz.nu with the sanitizers"; tail -6 "$WORK/build.err"
elif ASAN_OPTIONS=detect_leaks=1 LSAN_OPTIONS=use_stacks=0 \
    "$WORK/fuzz_san" "${VIDEO_FUZZ_ROUNDS:-1500}" "${VIDEO_FUZZ_SEED:-1}" "$WORK/keep" $CLIPS > "$WORK/fuzz.txt" 2>&1; then
    ok "$(tail -1 "$WORK/fuzz.txt")"
else
    bad "fuzz"; tail -20 "$WORK/fuzz.txt"
    [ -n "${VIDEO_FUZZ_KEEP:-}" ] && cp "$WORK"/keep/* "$VIDEO_FUZZ_KEEP"/
fi

echo
echo "$PASS passed, $FAIL failed, $SKIP skipped"
[ "$FAIL" -eq 0 ]
