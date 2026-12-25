#!/usr/bin/env python3
# The official conformance streams: each decodes to the samples of its
# reference, or is refused with the reason.
#
#   h264_official.py <h264_conf> <dir> [<filter>]
#
# <dir> has the archives as the ITU publishes them, <dir>/AVCv1/AUD_MW_E.zip
# and so on. h264_official.txt says what is expected of each; an archive that
# is not there counts as a failure. Every stream is decoded by one thread and
# by four.
import os
import re
import subprocess
import sys
import tempfile
import zipfile


def take(archive, name, to):
    """The file `name` out of an archive, or out of an archive inside it."""
    with zipfile.ZipFile(archive) as z:
        inner = []
        for m in z.infolist():
            base = os.path.basename(m.filename.replace("\\", "/"))
            if base == name:
                with z.open(m) as i, open(to, "wb") as o:
                    while True:
                        b = i.read(1 << 20)
                        if not b:
                            return True
                        o.write(b)
            if base.lower().endswith(".zip"):
                inner.append(m)
        for m in inner:
            path = to + ".zip"
            with open(path, "wb") as o:
                o.write(z.read(m))
            if take(path, name, to):
                return True
    return False


def main():
    tool, where = sys.argv[1], sys.argv[2]
    pick = sys.argv[3] if len(sys.argv) > 3 else ""
    here = os.path.dirname(os.path.abspath(__file__))
    bad = decoded = refused = 0
    with tempfile.TemporaryDirectory() as d:
        for line in open(os.path.join(here, "h264_official.txt")):
            if line.startswith("#") or not line.strip():
                continue
            kind, name, stream, count, want = line.rstrip("\n").split(" ", 4)
            if not re.search(pick, name):
                continue
            path = os.path.join(d, "s.264")
            archive = os.path.join(where, kind, name + ".zip")
            if not os.path.exists(archive) or not take(archive, stream.replace("%20", " "), path):
                print("MISSING %s/%s" % (kind, name))
                bad += 1
                continue
            for threads in ("1", "4"):
                r = subprocess.run([tool, path, "-", threads], capture_output=True, text=True)
                said = r.stderr.strip().split("\n")
                got = " ".join(r.stdout.split()[:2])
                right = want in said if count == "refused" else said == [""] and got == count + " " + want
                if r.returncode or not right:
                    print("DIFF %s/%s, %s threads: exit %d, %s %s" % (kind, name, threads, r.returncode, got, said[0][:200]))
                    bad += 1
                    break
            else:
                decoded += count != "refused"
                refused += count == "refused"
                print("ok %s/%s" % (kind, name))
    print("%d official streams decode to their checksums, %d are refused by name, %d failed" % (decoded, refused, bad))
    return bad != 0


sys.exit(main())
