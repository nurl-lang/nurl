#!/bin/sh
# The small clips in tests/data and what is expected of them (<clip>.txt).
#
#   tests/make_data.sh <dump>            check every clip, rewrite the .txt
#   tests/make_data.sh <dump> <name>...  make these clips again first
#
# Needs ffmpeg and python. The clips are test patterns, so they are nobody's.
# An expectation is only recorded when ffprobe sees the same packets and
# every selection gives the frames of a full decode. (Files that
# make_mp4.py and make_mkv.py put together are held against the lists they
# are made from instead, see there.)
set -eu
cd "$(dirname "$0")"
DUMP="$1"; shift

make() { # name, size, rate, seconds, then ffmpeg's options
    f="data/$1"; size="$2"; rate="$3"; len="$4"; shift 4
    ffmpeg -nostdin -loglevel error -y -bitexact -f lavfi -i "testsrc2=s=$size:r=$rate:d=$len" \
        -f lavfi -i "sine=f=440:r=8000:d=$len" -map_metadata -1 -fflags +bitexact -flags:v +bitexact "$@" "$f"
}

for n in "$@"; do
    case "$n" in
        mjpeg_pcm.avi)  make "$n" 98x66 10 0.8 -c:v mjpeg -q:v 9 -c:a pcm_u8 ;;
        mjpeg_422.avi)  make "$n" 64x48 30000/1001 0.3 -an -pix_fmt yuvj422p -c:v mjpeg -q:v 9 ;;
        mjpeg_turned.mp4)
            # turned as a phone does it, sound beside it
            make "$n" 98x66 10 0.8 -c:v mjpeg -q:v 9 -c:a aac -b:a 16k
            ffmpeg -nostdin -loglevel error -y -bitexact -display_rotation 270 -i "data/$n" -c copy \
                -movflags +faststart data/turned.mp4
            mv data/turned.mp4 "data/$n" ;;
        mjpeg_fragments.mp4)
            make "$n" 98x66 10 0.8 -c:v mjpeg -q:v 9 -c:a aac -b:a 16k \
                -movflags +empty_moov+default_base_moof -frag_duration 300000 ;;
        mjpeg_edits.mp4)
            python3 make_mp4.py --edits "data/$n" ;;
        mjpeg_cues.mkv)
            make "$n" 98x66 10 0.8 -c:v mjpeg -q:v 9 -c:a aac -b:a 16k -cluster_time_limit 300 ;;
        parts_*.mkv)
            seed="${n#parts_}"; python3 make_mkv.py --one "${seed%.mkv}" "data/$n" ;;
        *) echo "make_data.sh: no recipe for $n" >&2; exit 1 ;;
    esac
done

for f in data/*; do
    case "$f" in *.txt) continue ;; esac
    case "$f" in *_edits*|*parts_*) ;; *) python3 packets_vs_ffprobe.py "$DUMP" "$f" ;; esac
    python3 selection.py "$DUMP" "$f"
    { "$DUMP" packets "$f"; "$DUMP" frames "$f"; } > "$f.txt"
done
ls -l data
