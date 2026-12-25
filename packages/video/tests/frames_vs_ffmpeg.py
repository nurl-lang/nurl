#!/usr/bin/env python3
# Every frame's samples against ffmpeg's decode, bit for bit.
#
#   frames_vs_ffmpeg.py <dump> <file> ...
#
# For codecs whose standard says what every sample is, such as H.264.
import hashlib
import os
import subprocess
import sys
import tempfile


def main():
    tool, bad = sys.argv[1], 0
    with tempfile.TemporaryDirectory() as d:
        for path in sys.argv[2:]:
            out = os.path.join(d, "ours.yuv")
            r = subprocess.run([tool, "raw", path, out], capture_output=True, text=True)
            ours = open(out, "rb").read() if os.path.exists(out) else b""
            theirs = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-noautorotate", "-i", path, "-map", "0:V:0",
                                     "-fps_mode", "passthrough", "-f", "rawvideo", "-"], capture_output=True).stdout
            same = ours == theirs and ours and "trouble" not in r.stdout
            bad += not same
            print("%s %s: %s, %s" % ("same" if same else "DIFF", os.path.basename(path), r.stdout.strip().replace("\n", " ")[-200:],
                                     hashlib.md5(theirs).hexdigest()))
            if os.path.exists(out):
                os.remove(out)
    return bad != 0


sys.exit(main())
