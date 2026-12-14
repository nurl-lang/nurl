#!/usr/bin/env python3
"""tools/ext4/mutate.py IMAGE SRC OUT SEED [N] — copy IMAGE to OUT with N (default
1..8) random bytes changed inside its METADATA blocks (every block in use
that no regular file's data occupies: superblock, descriptors, bitmaps,
inode tables, directories, extent and index nodes, the journal). Feeds the
ext4 gate's hostile-image pass. Dev-only (a test tool).
"""
import os, random, subprocess, sys

def meta_blocks(img, src):
    out = subprocess.run(['dumpe2fs', img], capture_output=True, text=True).stdout
    lines = out.splitlines()
    bs = int([l for l in lines if l.startswith('Block size:')][0].split()[-1])
    nblk = int([l for l in lines if l.startswith('Block count:')][0].split()[-1])
    free = set()
    for l in lines:
        l = l.strip()
        if l.startswith('Free blocks:') and not l.startswith('Free blocks: ') is False:
            for part in l[len('Free blocks:'):].split(','):
                part = part.strip()
                if not part:
                    continue
                a, _, b = part.partition('-')
                for x in range(int(a), int(b or a) + 1):
                    free.add(x)
    data = set()
    for dp, dns, fns in os.walk(src):
        for f in fns:
            fp = os.path.join(dp, f)
            if os.path.islink(fp):
                continue
            rel = '/' + os.path.relpath(fp, src)
            # Only the file's DATA blocks: `debugfs blocks` lists its
            # extent-tree (and indirect) blocks too, and those are
            # metadata this tool must be able to mutate. `ex -l` prints
            # the leaf extents (logical, physical start-end).
            r = subprocess.run(['debugfs', '-R', 'ex -l "%s"' % rel, img], capture_output=True, text=True).stdout
            for line in r.splitlines():
                w = line.replace('/', ' ').replace('-', ' ').split()
                # level/levels entry/entries lstart - lend pstart - pend len
                if len(w) >= 9 and w[0].isdigit() and w[2].isdigit():
                    try:
                        ps, pe = int(w[6]), int(w[7])
                    except ValueError:
                        continue
                    if pe >= ps and pe - ps < 1 << 20:
                        data.update(range(ps, pe + 1))
    return bs, [b for b in range(nblk) if b not in free and b not in data]

def main():
    img, src, out, seed = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4])
    rnd = random.Random(seed)
    cache = img + '.meta'
    if os.path.exists(cache):
        bs, blocks = eval(open(cache).read())
    else:
        bs, blocks = meta_blocks(img, src)
        open(cache, 'w').write(repr((bs, blocks)))
    data = bytearray(open(img, 'rb').read())
    n = int(sys.argv[5]) if len(sys.argv) > 5 else rnd.randint(1, 8)
    for _ in range(n):
        b = rnd.choice(blocks)
        off = b * bs + rnd.randrange(bs)
        kind = rnd.random()
        if kind < 0.5:
            data[off] ^= 1 << rnd.randrange(8)
        elif kind < 0.8:
            data[off] = rnd.choice([0, 0xff, 0x7f, 0x80, 1, rnd.randrange(256)])
        else:
            # a 16- or 32-bit field set to an extreme
            w = rnd.choice([2, 4])
            v = rnd.choice([0, 1, (1 << (8 * w)) - 1, 1 << (8 * w - 1), rnd.randrange(1 << (8 * w))])
            data[off:off + w] = v.to_bytes(w, 'little')[:len(data[off:off + w])]
    open(out, 'wb').write(data)

if __name__ == '__main__':
    main()
