#!/usr/bin/env bash
# make.sh — the film from its source, start to finish. See README.md.
#
#   ./make.sh voice <model.onnx> <voice.bin>   the narrator (Kokoro-82M's files)
#   ./make.sh sound                            the music, the effects and the mix
#   ./make.sh film                             the pictures, and the video file
#   ./make.sh still <seconds> <out.png>        one frame
#
# Needs: nurl on PATH, and ffmpeg for the last step, which only packs finished
# frames and samples into an .mp4. JOBS=n renders in n processes (default 4).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
mkdir -p cache out
LAST=4619
LIB="${NURL_STDLIB_DIR:-${NURL_HOME:-$HOME/.nurl}/stdlib}"
[[ -d "$LIB" ]] || LIB=../../stdlib

# The wall of code in the film: this program first, then what it stands on.
wall() {
    cat film.nu s_open.nu s_error.nu s_cut.nu s_cert.nu s_race.nu s_runs.nu s_reveal.nu s_end.nu \
        sound.nu voice/voice.nu voice/run.nu voice/onnx.nu voice/ops.nu voice/nn.nu voice/stft.nu voice/math.nu voice/tensor.nu \
        kit.nu gfx.nu font.nu gb.nu ../gameboy/core.nu \
        "$LIB"/core/vec.nu "$LIB"/core/string.nu "$LIB"/std/fs.nu "$LIB"/std/float.nu \
        "$LIB"/core/slice.nu "$LIB"/std/thread.nu "$LIB"/ext/json.nu > cache/all.txt
    head -10000 cache/all.txt > assets/source.txt
}
X264=(-c:v libx264 -preset "${PRESET:-medium}" -crf "${CRF:-15}" -pix_fmt yuv420p
      -vf "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p"
      -colorspace bt709 -color_primaries bt709 -color_trc bt709)
pack() { ffmpeg -v error -y -f rawvideo -pix_fmt rgb24 -s 1080x1920 -r 60 -i - "$@"; }
part() { ./film "$1" "$2" | pack -threads 1 "${X264[@]}" "chunks/$(printf %05d "$1").mp4"; }
frames() { # frames <first> <last>: in pieces of a second, several at a time
    local s
    for ((s = $1; s <= $2; s += 60)); do
        while (($(jobs -rp | wc -l) >= ${JOBS:-4})); do wait -n; done
        part "$s" $((s + 59 > $2 ? $2 : s + 59)) &
    done
    wait
}

case "${1:-}" in
voice)
    (cd voice && nurl voice.nu)
    mkdir -p cache/voice
    ./voice/voice "$2" "$3" voice/script.txt cache/voice
    ;;
sound)
    nurl sound.nu
    ./sound cache/voice cache/film.f32
    ;;
film)
    wall
    nurl film.nu
    rm -rf chunks && mkdir chunks
    frames 0 $LAST
    # The wall of frames shows every frame of the film, its own included:
    # that second is drawn again now that they all exist.
    frames 3660 3779
    for f in chunks/*.mp4; do echo "file '$PWD/$f'"; done > cache/list.txt
    ffmpeg -v error -y -f concat -safe 0 -i cache/list.txt -f f32le -ar 48000 -ac 2 -i cache/film.f32 \
        -c:v copy -c:a aac -b:a 256k -shortest -movflags +faststart out/film.mp4
    ;;
still)
    [[ -f assets/source.txt ]] || wall
    [[ -x film ]] || nurl film.nu
    ./film at "$(awk -v t="$2" 'BEGIN { printf "%d", t * 60 + 0.5 }')" | pack -frames:v 1 "$3"
    ;;
*)
    sed -n '2,12p' "$0"
    exit 2
    ;;
esac
