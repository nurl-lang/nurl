#!/bin/sh
# ============================================================
#  packages/video — test suite
#
#  Run from the package dir:  ./tests/video_test.sh
#
#  What is asserted: the parts (tests/units.nu); the packets and frames of
#  the clips in tests/data against what is recorded beside them; the
#  packets against ffprobe's, and of MP4 and Matroska files put together at
#  random against the lists they are made from; every sample of H.264 against
#  ffmpeg's decode, of files and of streams coded with random settings; how
#  much time and memory small files take that ask for a lot; every
#  way to pick frames against a full decode; what decoding costs in
#  instructions (tests/cost_gate.sh); the CLI's files; the videos it
#  writes, and that what the H.264 encoder makes of random films decodes, by
#  ffmpeg and by this package, to the samples it expects, with the same bytes
#  at any number of threads; that threads do not touch each other's data; and that malformed
#  input is an error, never a crash: a list of bad files, then a run of the
#  fuzzer with the sanitizers on. VIDEO_STREAMS, VIDEO_MADE_FILES and
#  VIDEO_FUZZ_ROUNDS make the random parts longer, VIDEO_FUZZ_SEED different,
#  VIDEO_FUZZ_KEEP=<dir> keeps what is found. With the official conformance
#  streams of ITU-T H.264.1 in a directory, H264_CONFORMANCE=<dir> checks
#  those too.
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

# The dependencies as an installed package has them.
[ -e deps/image ] || { mkdir -p deps && ln -s ../../image deps/image; }
[ -e deps/audio ] || { mkdir -p deps && ln -s ../../audio deps/audio; }

echo "[1/13] everything builds"
for p in src/main.nu:video tests/units.nu:units tests/dump.nu:dump tests/write.nu:write tests/h264_conf.nu:h264_conf tests/encode.nu:encode; do
    if ! $NURL "${p%%:*}" "$WORK/${p##*:}" >/dev/null 2>"$WORK/build.err"; then
        bad "${p%%:*}"; tail -6 "$WORK/build.err"
        echo; echo "$PASS passed, $FAIL failed, $SKIP skipped"; exit 1
    fi
done
ok "built"

echo "[2/13] --version agrees with nurl.toml"
manifest=$(sed -n 's/^version = "\(.*\)"/\1/p' nurl.toml | head -1)
got=$("$WORK/video" --version)
if [ "$got" = "video $manifest" ]; then
    ok "version $manifest"
else
    bad "--version says '$got', manifest says '$manifest'"
fi

echo "[3/13] MJPEG AVI: probe, fps stride, re-extraction replaces"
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

echo "[4/13] malformed input is an error, not a crash"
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

echo "[5/13] what the package cannot read goes to ffmpeg — or says what to do"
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

echo "[6/13] times, index, reading, frames"
if "$WORK/units" > "$WORK/units.txt"; then ok "$(grep -c '^  ok' "$WORK/units.txt") checks"; else
    bad "tests/units.nu"; grep FAIL "$WORK/units.txt"
fi

echo "[7/13] the clips in tests/data"
CLIPS=""
vf=0; n=0
for c in tests/data/*; do
    case "$c" in *.txt) continue ;; esac
    CLIPS="$CLIPS $c"; n=$((n+1))
    { "$WORK/dump" packets "$c"; "$WORK/dump" frames "$c"; } > "$WORK/got.txt" 2>&1
    cmp -s "$WORK/got.txt" "$c.txt" || { bad "$c"; diff "$c.txt" "$WORK/got.txt" | head -5; vf=1; }
done
[ "$vf" -eq 0 ] && ok "$n clips give the packets and frames recorded for them"

echo "[8/13] packets against ffprobe, selections against a full decode"
MADE=""
[ -f "$WORK/walk.avi" ] && MADE="$WORK/walk.avi"
if command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1; then
    clip() { # name, then ffmpeg's output options
        n="$WORK/$1"; shift
        ffmpeg -nostdin -loglevel error -y -f lavfi -i testsrc2=s=160x96:r=25:d=3 \
            -f lavfi -i sine=f=440:r=8000:d=3 "$@" "$n" && MADE="$MADE $n" \
            || bad "ffmpeg did not make $(basename "$n")"
    }
    clip pcm.avi -c:v mjpeg -c:a pcm_s16le
    clip mp3.avi -c:v mjpeg -c:a libmp3lame
    clip ntsc.avi -r 30000/1001 -pix_fmt yuvj422p -c:v mjpeg -c:a ac3 -ar 32000
    clip h264.avi -c:v libx264 -bf 2 -g 20 -c:a libmp3lame
    clip aac.mp4 -c:v mjpeg -c:a aac
    clip pcm.mov -c:v mjpeg -c:a pcm_s24le -movflags faststart
    clip fragments.mp4 -c:v mjpeg -c:a aac -movflags empty_moov -frag_duration 200000
    clip bframes_h264.mp4 -c:v libx264 -bf 3 -g 20 -c:a aac
    clip vfr_h264.mov -vf "select='not(mod(n\,3))+not(mod(n\,5))'" -vsync vfr -c:v libx264 -bf 2 -c:a pcm_s16be
    clip dash_h264.mp4 -c:v libx264 -bf 2 -g 20 -c:a aac -movflags dash+global_sidx -frag_duration 500000
    clip whole_h264.mp4 -c:v libx264 -bf 3 -g 40 -c:a aac
    clip pcm.mkv -c:v mjpeg -c:a pcm_s16le
    clip front.mkv -c:v mjpeg -c:a aac -cues_to_front 1 -reserve_index_space 5000
    clip bframes_h264.mkv -c:v libx264 -bf 3 -g 20 -c:a aac
    clip live_h264.mkv -c:v libx264 -bf 2 -g 20 -c:a ac3 -live 1
    # packets marked as key which are no beginning, and such whose next ones
    # are shown before them
    clip refresh_h264.mp4 -c:v libx264 -x264-params intra-refresh=1:keyint=20 -an
    clip refresh_h264.mkv -c:v libx264 -x264-params intra-refresh=1:keyint=20 -an
    clip open_h264.mp4 -c:v libx264 -x264-params open-gop=1:keyint=15:bframes=5:b-adapt=0:ref=4 -an
    clip sound.webm -vn -c:a libopus -ar 48000
    # begins between key packets, which leaves an edit list
    ffmpeg -nostdin -loglevel error -y -ss 1.9 -i "$WORK/whole_h264.mp4" -t 0.8 -c copy "$WORK/trimmed_h264.mp4" \
        && MADE="$MADE $WORK/trimmed_h264.mp4" || bad "ffmpeg did not make trimmed_h264.mp4"
fi
if [ -n "$PY" ] && command -v ffprobe >/dev/null 2>&1; then
    JUDGED=""
    for c in $CLIPS $MADE; do case $c in *_edits.*|*parts_*) ;; *) JUDGED="$JUDGED $c" ;; esac; done
    if "$PY" tests/packets_vs_ffprobe.py "$WORK/dump" $JUDGED > "$WORK/packets.txt"; then
        ok "packets of $(grep -c '^same' "$WORK/packets.txt") files are ffprobe's"
    else bad "packets differ"; grep DIFF "$WORK/packets.txt"; fi
else skip "needs python and ffprobe"; fi
if [ -n "$PY" ]; then
    if "$PY" tests/make_mp4.py "$WORK/dump" "${VIDEO_MADE_FILES:-400}" "${VIDEO_FUZZ_SEED:-1}" "$WORK" > "$WORK/mp4s.txt"; then
        ok "random MP4s: $(tail -1 "$WORK/mp4s.txt")"
    else bad "random MP4s"; tail -5 "$WORK/mp4s.txt"; fi
    if "$PY" tests/make_mkv.py "$WORK/dump" "${VIDEO_MADE_FILES:-400}" "${VIDEO_FUZZ_SEED:-1}" "$WORK" > "$WORK/mkvs.txt"; then
        ok "random Matroska files: $(tail -1 "$WORK/mkvs.txt")"
    else bad "random Matroska files"; tail -5 "$WORK/mkvs.txt"; fi
    if "$PY" tests/odd.py "$WORK/dump" "$WORK" > "$WORK/odd.txt" 2>&1; then
        ok "$(grep -c '^ok' "$WORK/odd.txt") files made to be slow or large are not"
    else bad "files made to be slow or large"; grep -v '^ok' "$WORK/odd.txt" | head -20; fi
    DECODED=""
    for c in $CLIPS $MADE; do case $c in *sound.*) ;; *) DECODED="$DECODED $c" ;; esac; done
    if "$PY" tests/selection.py "$WORK/dump" $DECODED > "$WORK/selection.txt"; then
        ok "seek, at and spread give the frames of a full decode ($(grep -c '^ok' "$WORK/selection.txt") files)"
    else bad "selection"; cat "$WORK/selection.txt"; fi
else skip "needs python"; fi

echo "[9/13] H.264, sample by sample"
if [ -n "$PY" ] && command -v ffmpeg >/dev/null 2>&1; then
    CODED=""
    for c in $CLIPS $MADE; do case $c in *h264*) CODED="$CODED $c" ;; esac; done
    # shellcheck disable=SC2086
    if "$PY" tests/frames_vs_ffmpeg.py "$WORK/dump" $CODED > "$WORK/coded.txt"; then
        ok "$(grep -c '^same' "$WORK/coded.txt") files decode as ffmpeg decodes them"
    else bad "H.264 differs"; grep -v '^same' "$WORK/coded.txt" | head -5; fi
    HERE="$PWD"
    if (cd "$WORK" && "$PY" "$HERE/tests/h264_matrix.py" ./h264_conf "${VIDEO_STREAMS:-40}" "${VIDEO_FUZZ_SEED:-1}") > "$WORK/matrix.txt"; then
        ok "$(tail -1 "$WORK/matrix.txt"), at 1 to 9 threads"
    else
        bad "H.264 streams"; tail -5 "$WORK/matrix.txt" | cut -c1-600
        [ -n "${VIDEO_FUZZ_KEEP:-}" ] && cp "$WORK"/h264_*.264 "$VIDEO_FUZZ_KEEP"/
    fi
    if (cd "$WORK" && "$PY" "$HERE/tests/h264_fields.py" ./h264_conf "${VIDEO_STREAMS:-40}" "${VIDEO_FUZZ_SEED:-1}") > "$WORK/fields.txt"; then
        ok "$(tail -1 "$WORK/fields.txt")"
    else
        bad "interlaced H.264 streams"; tail -5 "$WORK/fields.txt" | cut -c1-600
        [ -n "${VIDEO_FUZZ_KEEP:-}" ] && cp "$WORK"/h264_fields_*.264 "$VIDEO_FUZZ_KEEP"/
    fi
else skip "needs python and ffmpeg"; fi
if [ -n "$PY" ]; then
    if "$PY" tests/h264_odd.py "$WORK/dump" "$WORK" > "$WORK/odd.txt" 2>&1; then
        ok "$(grep -c '^ok' "$WORK/odd.txt") streams made by hand stay within their time and memory"
    else bad "streams made by hand"; grep -v '^ok' "$WORK/odd.txt" | head -20; fi
else skip "streams made by hand (needs python)"; fi
if [ -n "${H264_CONFORMANCE:-}" ] && [ -n "$PY" ]; then
    if "$PY" tests/h264_official.py "$WORK/h264_conf" "$H264_CONFORMANCE" > "$WORK/official.txt"; then
        ok "$(tail -1 "$WORK/official.txt")"
    else bad "official streams"; grep -v '^ok' "$WORK/official.txt" | head -20; fi
else skip "official conformance streams (H264_CONFORMANCE is not set)"; fi

if command -v valgrind >/dev/null 2>&1; then
    if NURL="$NURL" tests/cost_gate.sh > "$WORK/cost.txt" 2>&1; then ok "$(sed -n 's/^PASS //p' "$WORK/cost.txt")"
    else bad "the cost of decoding"; cat "$WORK/cost.txt"; fi
else skip "the cost of decoding (needs valgrind)"; fi

echo "[10/13] videos the package writes"
mkdir -p "$WORK/written"
vf=0
# shellcheck disable=SC2086
"$WORK/write" "$WORK/written" $CLIPS > "$WORK/write.txt" || { bad "tests/write.nu"; cat "$WORK/write.txt"; vf=1; }
# a disk that is full, as far as a file can tell
mkdir -p "$WORK/full"
( trap '' XFSZ; ulimit -f 16; exec "$WORK/write" "$WORK/full" full ) > "$WORK/full.txt" || { bad "a full disk"; cat "$WORK/full.txt"; vf=1; }
rm -r "$WORK/written/places"
# the CLI: images to a video and back
if [ -d "$WORK/walk_frames" ]; then
    for c in avi mp4; do
        "$WORK/video" join "$WORK/walk_frames" --out "$WORK/written/joined.$c" --fps 12 > "$WORK/join.txt" 2>&1 \
            || { bad "video join to .$c failed"; cat "$WORK/join.txt"; vf=1; }
    done
    # (out of an AVI a JPEG comes as it is)
    "$WORK/video" frames "$WORK/written/joined.avi" --fps 12 --out "$WORK/again" -q > /dev/null 2>&1
    diff -r "$WORK/walk_frames" "$WORK/again" > /dev/null || { bad "images joined and taken apart again differ"; vf=1; }
fi
# what is no image, or cannot be listed, is no video, and an older one stays
printf 'kept' > "$WORK/older.mp4"
printf '\377\330\377\300\000\013\010\000\001\000\001\001\001\021\000\377\331' > "$WORK/hollow.jpg"
printf 'P6 1 1 255\nabc' > "$WORK/dot.ppm"
mkdir -p "$WORK/shut" && chmod 000 "$WORK/shut"
for what in "$WORK/hollow.jpg" "$WORK/shut" "$WORK/nowhere"; do
    [ "$what" = "$WORK/shut" ] && [ -r "$what" ] && continue  # root lists it all
    if "$WORK/video" join "$WORK/dot.ppm" "$what" --out "$WORK/older.mp4" > /dev/null 2>&1; then
        bad "joined $(basename "$what")"; vf=1
    fi
done
chmod 700 "$WORK/shut"
[ "$(cat "$WORK/older.mp4")" = kept ] || { bad "an older video was replaced by a broken one"; vf=1; }
if command -v ffprobe >/dev/null 2>&1 && command -v ffmpeg >/dev/null 2>&1; then
    for c in "$WORK"/written/*; do
        said=$(ffmpeg -nostdin -v error -i "$c" -f null - 2>&1)
        [ -z "$said" ] || { bad "ffmpeg on $(basename "$c"): $said"; vf=1; }
    done
    # (of an AVI's empty chunks ffprobe makes packets, this package none)
    # shellcheck disable=SC2046
    if [ -n "$PY" ] && ! "$PY" tests/packets_vs_ffprobe.py "$WORK/dump" $(ls "$WORK"/written/* | grep -v held.avi) > "$WORK/written.txt"; then
        bad "packets of written files differ from ffprobe's"; grep DIFF "$WORK/written.txt"; vf=1
    fi
fi
[ "$vf" -eq 0 ] && ok "$(tail -1 "$WORK/write.txt"), $(ls "$WORK/written" | wc -l | tr -d ' ') files"

echo "[11/13] films: H.264 and AAC"
if [ -n "$PY" ] && command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1; then
    mkdir -p "$WORK/films"
    if "$PY" tests/encode_matrix.py "$WORK/encode" "$WORK/h264_conf" "${VIDEO_STREAMS:-40}" "${VIDEO_FUZZ_SEED:-1}" "$WORK/films" > "$WORK/encoded.txt" 2>&1; then
        ok "$(tail -1 "$WORK/encoded.txt")"
    else bad "random films"; tail -5 "$WORK/encoded.txt" | cut -c1-600; fi
    if "$PY" tests/film_check.py "$WORK/video" "$WORK/films" > "$WORK/film.txt" 2>&1; then
        ok "pictures, colours, times and sound of films: $(grep -c '^ok' "$WORK/film.txt") checks"
    else bad "films"; grep -v '^ok' "$WORK/film.txt" | head -10; fi
    if "$PY" tests/packets_vs_ffprobe.py "$WORK/dump" "$WORK"/films/film_*.mp4 "$WORK"/films/film_*.mov "$WORK"/films/film_*.m4v > "$WORK/written.txt"; then
        ok "packets of $(grep -c '^same' "$WORK/written.txt") films are ffprobe's"
    else bad "packets of films"; grep DIFF "$WORK/written.txt"; fi
    # one that cannot be made leaves nothing behind, and an older one as it was
    printf 'kept' > "$WORK/older.mp4"
    if "$WORK/video" join "$WORK/films/film_plain.mp4.d" "$WORK/films/film_ntsc.mov.d" --out "$WORK/older.mp4" --crf 30 > /dev/null 2>&1 \
        || [ "$(cat "$WORK/older.mp4")" != kept ] || ls "$WORK" | grep -q video.part; then
        bad "a film of pictures of two sizes"
    else ok "a film that breaks off leaves an older one"; fi
else skip "films (needs python, ffmpeg and ffprobe)"; fi

echo "[12/13] threads"
if ! NURL_SAN=thread $NURL tests/encode.nu "$WORK/encode_threads" >/dev/null 2>"$WORK/build.err"; then
    bad "tests/encode.nu with the thread sanitizer"; tail -6 "$WORK/build.err"
else
    vf=0
    for k in 3 17 25 41; do
        "$WORK/encode_threads" "$k" "$WORK/a.264" 7 > "$WORK/threads.txt" 2> "$WORK/threads.err" \
            || { bad "encoding film $k with threads"; head -20 "$WORK/threads.err"; vf=1; }
        "$WORK/encode" "$k" "$WORK/b.264" 1 | cmp -s - "$WORK/threads.txt" && cmp -s "$WORK/a.264" "$WORK/b.264" \
            || { bad "film $k comes out differently with threads"; vf=1; }
    done
    [ "$vf" -eq 0 ] && ok "4 films encoded by 7 threads"
fi
if ! NURL_SAN=thread $NURL tests/dump.nu "$WORK/dump_threads" >/dev/null 2>"$WORK/build.err"; then
    bad "tests/dump.nu with the thread sanitizer"; tail -6 "$WORK/build.err"
else
    vf=0; n=0
    for c in tests/data/*h264*; do
        case "$c" in *.txt) continue ;; esac
        n=$((n+1))
        "$WORK/dump_threads" frames "$c" > "$WORK/threads.txt" 2> "$WORK/threads.err"
        rc=$?
        { "$WORK/dump" packets "$c"; cat "$WORK/threads.txt"; } | cmp -s - "$c.txt" && [ "$rc" = 0 ] \
            || { bad "$c with threads (exit $rc)"; head -20 "$WORK/threads.err"; vf=1; }
        "$WORK/dump_threads" spread "$c" 5 > "$WORK/threads.txt" 2> "$WORK/threads.err"
        rc=$?
        "$WORK/dump" spread "$c" 5 | cmp -s - "$WORK/threads.txt" && [ "$rc" = 0 ] \
            || { bad "a selection of $c with threads (exit $rc)"; head -20 "$WORK/threads.err"; vf=1; }
    done
    [ "$vf" -eq 0 ] && ok "$n H.264 clips, no two threads at the same data"
fi

echo "[13/13] damaged files, under the sanitizers"
mkdir -p "$WORK/keep"
if ! NURL_SAN=1 $NURL tests/fuzz.nu "$WORK/fuzz_san" >/dev/null 2>"$WORK/build.err"; then
    bad "tests/fuzz.nu with the sanitizers"; tail -6 "$WORK/build.err"
else
    # one that never ends is found by the clock: $WORK/keep/running is the file
    ROUNDS="${VIDEO_FUZZ_ROUNDS:-1500}"
    LIMIT=""
    command -v timeout >/dev/null 2>&1 && LIMIT="timeout $((ROUNDS / 5 + 120))"
    # shellcheck disable=SC2086
    ASAN_OPTIONS=detect_leaks=1 LSAN_OPTIONS=use_stacks=0 \
        $LIMIT "$WORK/fuzz_san" "$ROUNDS" "${VIDEO_FUZZ_SEED:-1}" "$WORK/keep" $CLIPS > "$WORK/fuzz.txt" 2>&1
    rc=$?
    if [ "$rc" = 0 ]; then ok "$(tail -1 "$WORK/fuzz.txt")"
    else
        if [ "$rc" = 124 ]; then bad "fuzz: a file takes forever"; else bad "fuzz"; fi
        tail -20 "$WORK/fuzz.txt"
        [ -n "${VIDEO_FUZZ_KEEP:-}" ] && cp "$WORK"/keep/* "$VIDEO_FUZZ_KEEP"/
    fi
fi

echo
echo "$PASS passed, $FAIL failed, $SKIP skipped"
[ "$FAIL" -eq 0 ]
