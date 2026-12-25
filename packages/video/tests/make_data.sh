#!/bin/sh
# The small clips in tests/data and what is expected of them (<clip>.txt).
#
#   tests/make_data.sh <dump>            check every clip, rewrite the .txt
#   tests/make_data.sh <dump> <name>...  make these clips again first
#
# Needs ffmpeg and python. The clips are test patterns, so they are nobody's.
# An expectation is only recorded when ffprobe sees the same packets and
# every selection gives the frames of a full decode, and those of H.264 are
# ffmpeg's. (Files that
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
        h264_baseline.mp4)
            # several slices, small partitions, many references
            make "$n" 66x50 10 1.6 -an -c:v libx264 -profile:v baseline -qp 30 \
                -x264-params ref=5:slices=3:partitions=all:me=esa:subme=9:keyint=9:chroma-qp-offset=4 ;;
        h264_main.mkv)
            make "$n" 98x66 10 2 -an -c:v libx264 -profile:v main -qp 32 \
                -x264-params ref=4:bframes=5:b-pyramid=normal:b-adapt=0:weightp=2:weightb=1:direct=temporal:partitions=all:subme=9:open-gop=1:keyint=8 ;;
        h264_high.mp4)
            make "$n" 98x66 30000/1001 0.7 -an -c:v libx264 -profile:v high -crf 30 \
                -x264-params ref=3:bframes=2:direct=spatial:8x8dct=1:partitions=all:subme=10:cqm=jvt:constrained-intra=1:keyint=12 ;;
        h264_cavlc.avi)
            # start codes, and a container that knows no times
            make "$n" 98x66 10 1.6 -an -c:v libx264 -profile:v high -qp 33 \
                -x264-params cabac=0:ref=2:bframes=3:8x8dct=1:partitions=all:keyint=7:deblock=2,-1 ;;
        h264_pairs.mp4)
            # interlaced, its macroblocks in pairs
            ffmpeg -nostdin -loglevel error -y -bitexact -f lavfi -i "testsrc2=s=98x68:r=20:d=2.4" \
                -vf interlace=lowpass=0:scan=bff -an -c:v libx264 -profile:v high -qp 32 \
                -x264-params bff=1:ref=3:bframes=3:b-pyramid=normal:direct=temporal:8x8dct=1:partitions=all:subme=8:keyint=10:slices=2:threads=1 "data/$n" ;;
        h264_fields.mp4)
            # interlaced in every way there is, written by hand
            python3 h264_fields.py write "data/$n" 150 ;;
        h264_cost.mp4)
            # larger, and with noise in it, for cost_gate.sh
            ffmpeg -nostdin -loglevel error -y -bitexact \
                -f lavfi -i "mandelbrot=s=352x288:r=25:start_scale=0.3:end_scale=0.05,noise=alls=6:allf=t" -frames:v 24 \
                -vf "crop=320:240:x='16+12*sin(n/3)':y='20+9*cos(n/4)'" -pix_fmt yuv420p -an -c:v libx264 -profile:v high -crf 27 \
                -x264-params ref=3:bframes=3:b-adapt=0:8x8dct=1:partitions=all:subme=7:keyint=24:threads=1 "data/$n" ;;
        *) echo "make_data.sh: no recipe for $n" >&2; exit 1 ;;
    esac
done

for f in data/*; do
    case "$f" in *.txt) continue ;; esac
    case "$f" in *_edits*|*parts_*) ;; *) python3 packets_vs_ffprobe.py "$DUMP" "$f" ;; esac
    case "$f" in *h264*) python3 frames_vs_ffmpeg.py "$DUMP" "$f" ;; esac
    python3 selection.py "$DUMP" "$f"
    { "$DUMP" packets "$f"; "$DUMP" frames "$f"; } > "$f.txt"
done
ls -l data
