#!/bin/sh
# views.nu: the pictures of a video, straight from the decoder, against a full
# decode of it; and of one in a codec the video package does not decode, by
# way of ffmpeg. The clips are the video package's; ffmpeg makes more of them
# where it is installed.
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

WORK="$(mktemp -d -t recon-kit-views.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
FAIL=0

if ! $NURL tests/views.nu "$WORK/views" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL tests/views.nu does not build:"; tail -6 "$WORK/build.err"
    exit 1
fi

CLIPS=""
for c in h264_main.mkv h264_high.mp4 mjpeg_turned.mp4; do
    [ -f "deps/video/tests/data/$c" ] && CLIPS="$CLIPS deps/video/tests/data/$c"
done
if command -v ffmpeg >/dev/null 2>&1; then
    # shaken, so that frames differ in sharpness; and turned like a phone's
    ffmpeg -nostdin -loglevel error -y -f lavfi -i "testsrc2=s=400x240:r=25:d=6,gblur=sigma='1+mod(n\,3)':steps=1" \
        -pix_fmt yuv420p -c:v libx264 -bf 3 -g 60 "$WORK/upright.mp4" 2>/dev/null \
        || ffmpeg -nostdin -loglevel error -y -f lavfi -i "testsrc2=s=400x240:r=25:d=6" -pix_fmt yuv420p -c:v libx264 -bf 3 -g 60 "$WORK/upright.mp4"
    ffmpeg -nostdin -loglevel error -y -display_rotation 90 -i "$WORK/upright.mp4" -c copy "$WORK/walk.mp4" \
        && CLIPS="$CLIPS $WORK/walk.mp4"
fi
for c in $CLIPS; do
    echo "$(basename "$c")"
    "$WORK/views" "$c" "$WORK/frames" || FAIL=1
done

# A copy, for it is damaged and written beside.
cp deps/video/tests/data/mjpeg_turned.mp4 "$WORK/turned.mp4"
echo "turned.mp4, damaged, and all but endless"
"$WORK/views" "$WORK/turned.mp4" "$WORK/frames" odd || FAIL=1
cp deps/video/tests/data/mjpeg_pcm.avi "$WORK/sound.avi"
echo "files that say too little"
"$WORK/views" deps/video/tests/data/mjpeg_cues.mkv "$WORK/frames" told "$WORK/sound.avi" || FAIL=1

[ -e "$WORK/frames" ] && { echo "FAIL frames were written to files"; FAIL=1; }
if command -v ffmpeg >/dev/null 2>&1; then
    ffmpeg -nostdin -loglevel error -y -f lavfi -i "testsrc2=s=160x96:r=25:d=2" -pix_fmt yuv420p -c:v mpeg4 "$WORK/old.mp4"
    echo "old.mp4, in a codec that goes through ffmpeg"
    "$WORK/views" "$WORK/old.mp4" "$WORK/written" written || FAIL=1
fi
[ "$FAIL" -eq 0 ] && echo "PASS views" || echo "FAIL views"
exit $FAIL
