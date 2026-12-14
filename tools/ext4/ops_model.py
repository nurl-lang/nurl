#!/usr/bin/env python3
"""tools/ext4/ops_model.py — the host-side model of tools/ext4/e4ops.nu.

    ops_model.py apply DIR SCRIPT     apply SCRIPT to the tree at DIR
    ops_model.py gen DIR SEED N       print N random valid operations for DIR

`apply` does to a host directory what e4ops does to an image, so the two
trees must come out equal. `gen` walks a model of DIR and only emits
operations that succeed on it (so a failure on the image is a bug, not an
expected refusal). Dev-only (a test oracle).
"""
import os, random, shutil, sys

def pat(seed, off, n):
    return bytes(((seed * 131 + k * 7 + k // 512) & 255) for k in range(off, off + n))

def apply(root, script):
    for line in open(script):
        w = line.split()
        if not w:
            continue
        op = w[0]
        p = lambda s: os.path.join(root, s.lstrip('/'))
        if op == 'mkdir':
            os.mkdir(p(w[1]))
        elif op == 'rmdir':
            os.rmdir(p(w[1]))
        elif op == 'unlink':
            os.unlink(p(w[1]))
        elif op == 'rename':
            os.rename(p(w[1]), p(w[2]))
        elif op == 'trunc':
            os.truncate(p(w[1]), int(w[2]))
        elif op == 'sync':
            pass
        elif op == 'write':
            path, off, n, seed = p(w[1]), int(w[2]), int(w[3]), int(w[4])
            fd = os.open(path, os.O_WRONLY | os.O_CREAT, 0o644)
            os.pwrite(fd, pat(seed, off, n), off)
            os.close(fd)
        else:
            raise SystemExit('unknown op: ' + line)

def gen(root, seed, n):
    rnd = random.Random(seed)
    files, dirs = set(), {'/'}
    for dp, dns, fns in os.walk(root):
        rel = '/' + os.path.relpath(dp, root).replace('\\', '/')
        rel = '/' if rel == '/.' else rel
        dirs.add(rel)
        for f in fns:
            if not os.path.islink(os.path.join(dp, f)):
                files.add(rel.rstrip('/') + '/' + f)
    dirs.discard('/lost+found')
    sizes = {f: os.path.getsize(os.path.join(root, f.lstrip('/'))) for f in files}
    counter = [0]
    def fresh(parent):
        counter[0] += 1
        return parent.rstrip('/') + '/n%d_%d' % (seed, counter[0])
    def children(d):
        pre = d.rstrip('/') + '/'
        return [x for x in files | dirs if x.startswith(pre) and x != d]
    out = []
    while len(out) < n:
        r = rnd.random()
        if r < 0.35 or not files:
            d = rnd.choice(sorted(dirs))
            f = fresh(d) if (rnd.random() < 0.5 or not files) else rnd.choice(sorted(files))
            size = sizes.get(f, 0)
            off = rnd.choice([0, size, rnd.randrange(0, size + 1) if size else 0, rnd.randrange(0, 3 << 20)])
            ln = rnd.choice([1, 100, 4095, 4096, 4097, 70000, rnd.randrange(1, 600000)])
            out.append('write %s %d %d %d' % (f, off, ln, rnd.randrange(1, 1000)))
            files.add(f); sizes[f] = max(size, off + ln)
        elif r < 0.45:
            d = fresh(rnd.choice(sorted(dirs)))
            out.append('mkdir ' + d); dirs.add(d)
        elif r < 0.6:
            f = rnd.choice(sorted(files))
            out.append('unlink ' + f); files.discard(f); sizes.pop(f, None)
        elif r < 0.7:
            f = rnd.choice(sorted(files))
            ln = rnd.choice([0, 1, 4096, rnd.randrange(0, sizes[f] + 10000)])
            out.append('trunc %s %d' % (f, ln)); sizes[f] = ln
        elif r < 0.85:
            if rnd.random() < 0.7 and files:
                f = rnd.choice(sorted(files))
                dst = rnd.choice([fresh(rnd.choice(sorted(dirs)))] + sorted(files))
                if dst == f:
                    continue
                out.append('rename %s %s' % (f, dst))
                files.discard(f); sizes[dst] = sizes.pop(f); files.add(dst)
            else:
                cand = sorted(d for d in dirs if d != '/')
                if not cand:
                    continue
                d = rnd.choice(cand)
                parents = sorted(x for x in dirs if not (x == d or x.startswith(d.rstrip('/') + '/')))
                dst = fresh(rnd.choice(parents))
                out.append('rename %s %s' % (d, dst))
                moved = [x for x in children(d)]
                pre = d.rstrip('/') + '/'
                for x in moved:
                    nx = dst + '/' + x[len(pre):]
                    if x in files:
                        files.discard(x); files.add(nx); sizes[nx] = sizes.pop(x)
                    else:
                        dirs.discard(x); dirs.add(nx)
                dirs.discard(d); dirs.add(dst)
        elif r < 0.92:
            empty = sorted(d for d in dirs if d != '/' and not children(d))
            if not empty:
                continue
            d = rnd.choice(empty)
            out.append('rmdir ' + d); dirs.discard(d)
        else:
            out.append('sync')
    print('\n'.join(out))

if __name__ == '__main__':
    if sys.argv[1] == 'apply':
        apply(sys.argv[2], sys.argv[3])
    else:
        gen(sys.argv[2], int(sys.argv[3]), int(sys.argv[4]))
