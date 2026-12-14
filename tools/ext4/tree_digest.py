#!/usr/bin/env python3
"""tools/ext4/tree_digest.py DIR — the listing tools/ext4/e4ls.nu prints for
an ext4 image built from DIR, computed from DIR itself (sorted):

    d /path              a directory
    f /path SIZE CRC32   a regular file (CRC-32/IEEE of its bytes)
    l /path -> TARGET    a symlink

The source tree is the truth the image was built from, so the two listings
must be equal line for line. Dev-only (a test oracle), never on a user path.
"""
import os, sys, zlib

def main(root):
    out = []
    def walk(rel):
        full = os.path.join(root, rel.lstrip('/'))
        for name in os.listdir(full):
            p = (rel.rstrip('/') + '/' + name)
            fp = os.path.join(full, name)
            if os.path.islink(fp):
                out.append('l %s -> %s' % (p, os.readlink(fp)))
            elif os.path.isdir(fp):
                out.append('d %s' % p)
                walk(p)
            else:
                crc, n = 0, 0
                with open(fp, 'rb') as f:
                    while True:
                        b = f.read(1 << 20)
                        if not b:
                            break
                        crc = zlib.crc32(b, crc)
                        n += len(b)
                out.append('f %s %d %d' % (p, n, crc & 0xffffffff))
    walk('/')
    for line in sorted(out):
        print(line)

if __name__ == '__main__':
    main(sys.argv[1])
