#!/usr/bin/env python3
"""Views in the parts of structs, moved about by functions: does nurlc know which value
a view is of, once functions have taken the structs that hold it apart and put others
together?

A function that hands back a struct with one field of its argument says so in its
summary, by the part. Said without the part, the caller looked for the view where it was
not, and a read of it after its value had gone was accepted (AGORA-2254).

Each program makes some Vecs, puts views of them into structs, hands those through
functions that build structs out of parts of structs - read at once or in steps, by other
functions, stored through an `inout` - gives one Vec another value, and reads one view.
Where each view came from is followed as the program is made, so what nurlc has to say is
known, and nothing is run: a wrong program that is accepted is a hole, a right one that is
refused is counted. With --base another toolchain's nurlc is asked too.

    tools/fuzz/partfuzz.py [--count N] [--seed S] [--base REF|ROOT] [--keep DIR]

Exit 1 when a wrong program is accepted, or when nearly all the right ones are refused;
with --base, a wrong program that the base accepts as well is no failure.
"""
import argparse, os, random, re, shutil, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

from clofuzz import ROOT, nurlc
from ownmatrix import base_root

PRELUDE = '''$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

'''
class G:
    def __init__(s,r): s.r=r; s.types=[]; s.fns=[]; s.out=[]; s.n=0
    def name(s,p): s.n+=1; return f'{p}{s.n}'
    def mktypes(s):
        for i in range(s.r.randint(3,5)):
            fs=[]
            # (now and then one with more fields than a value's views are told apart in)
            for j in range(s.r.randint(9,12) if s.r.random()<.08 else s.r.randint(1,4)):
                c=s.r.random()
                if c<.5 or not s.types: fs.append((f'f{j}','S'))
                elif c<.9: fs.append((f'f{j}',s.r.choice(s.types)))
                else: fs.append((f'f{j}','i'))
            if all(t=='i' for _,t in fs): fs.append(('fz','S'))
            t=(f'T{i}',tuple(fs)); s.types.append(t)
            s.out.append(f': {t[0]} {{ '+' '.join(f'{s.ty(ft)} {fn}' for fn,ft in fs)+' }')
    def ty(s,t): return '( Slice i )' if t=='S' else 'i' if t=='i' else t[0]
    def places(s,t,p=()):
        "every (path, type) in t"
        yield p,t
        if isinstance(t,tuple):
            for fn,ft in t[1]: yield from s.places(ft,p+(fn,))
    def read(s,root,p):
        e=root
        for f in p: e=f'. {e} {f}'
        return e
    # a value: (expression, {slice path: provenance})
    def build(s,t,env,d=0):
        """a value of type t out of env = [(name,type,prov)]: statements go to s.st"""
        have=[(n,p,pr) for n,nt,pr in env for p,pt in s.places(nt) if pt==t]
        if have and (t in('S',) or s.r.random()<.55):
            n,p,pr=s.r.choice(have); return s.take(n,p,pr,env)
        if t=='i': return '1',{}
        # a function that makes it out of something we have
        fs=[f for f in s.fns if f[2]==t and any(pt==f[1] for _,nt,_ in env for _,pt in s.places(nt))]
        if fs and s.r.random()<.5 and d<3:
            f=s.r.choice(fs); e,pr=s.build(f[1],env,d+1)
            return f'( {f[0]} {e} )',{q:pr[o] for q,o in f[3].items()}
        es=[];prov={}
        for fn,ft in t[1]:
            e,pr=s.build(ft,env,d+1); es.append(e)
            for q,o in pr.items(): prov[(fn,)+q]=o
        return f'@ {t[0]} {{ '+' '.join(es)+' }',prov
    def take(s,n,p,pr,env):
        sub={q[len(p):]:o for q,o in pr.items() if q[:len(p)]==p}
        if len(p)>1 and s.r.random()<.4:
            k=s.r.randint(1,len(p)-1); t=[nt for nn,nt,_ in env if nn==n][0]
            for f in p[:k]: t=dict(t[1])[f]
            x=s.name('x'); s.st.append(f': {s.ty(t)} {x} {s.read(n,p[:k])}')
            return s.read(x,p[k:]),sub
        return s.read(n,p),sub
    def ident(s,t): return {p:p for p,pt in s.places(t) if pt=='S'}
    def fn(s):
        t=s.r.choice(s.types); u=s.r.choice(s.types); s.st=[]
        f=s.name('g')
        if s.r.random()<.25:
            # a store: another argument gets a part
            a=[(p,pt) for p,pt in s.places(u) if p and pt!='i']
            p,pt=s.r.choice(a); e,pr=s.build(pt,[('p',t,s.ident(t))])
            q=s.r.choice(['= '+s.read('q',p)+' '+e]); s.st.append(q)
            m={k:('q',k) for k in s.ident(u) if k[:len(p)]!=p}; m.update({p+k:('p',o) for k,o in pr.items()})
            s.out.append(f'@ {f} inout {u[0]} q {t[0]} p → v {{ '+' '.join(s.st)+' }'); s.stores.append((f,t,u,m)); return
        e,pr=s.build(u,[('p',t,s.ident(t))])
        s.out.append(f'@ {f} {t[0]} p → {u[0]} {{ '+' '.join(s.st)+f' ^ {e} }}'); s.fns.append((f,t,u,pr))
    def prog(s):
        s.mktypes(); s.stores=[]
        for _ in range(s.r.randint(2,6)): s.fn()
        nv=s.r.randint(2,4); s.st=[]; m=[]
        for i in range(nv): m.append(f': ~ ( Vec i ) v{i} ( load {10*i+10} )')
        def lit(t):
            if t=='S': i=s.r.randrange(nv); return f'( slice_from_vec [i] v{i} )',{():i}
            if t=='i': return '1',{}
            es=[];pr={}
            for fn,ft in t[1]:
                e,q=lit(ft); es.append(e); pr.update({(fn,)+k:o for k,o in q.items()})
            return f'@ {t[0]} {{ '+' '.join(es)+' }',pr
        env=[]
        for i in range(s.r.randint(1,2)):
            t=s.r.choice([f[1] for f in s.fns+s.stores]); e,pr=lit(t); n=f'a{i}'
            env.append((n,t,pr)); s.st.append(f': ~ {t[0]} {n} {e}')
        for i in range(s.r.randint(1,4)):
            av=[t for t in s.types if any(f[2]==t and any(pt==f[1] for _,nt,_ in env for _,pt in s.places(nt)) for f in s.fns)]
            st=[(f,en) for f in s.stores for en in env if en[1]==f[2] and any(pt==f[1] for _,nt,_ in env for _,pt in s.places(nt))]
            if st and s.r.random()<.5:
                f,en=s.r.choice(st); oth=[x for x in env if x is not en and any(pt==f[1] for _,pt in s.places(x[1]))]
                if oth:
                    e,pr=s.build(f[1],oth); s.st.append(f'( {f[0]} {en[0]} {e} )')
                    new={k:(en[2][o] if w=='q' else pr[o]) for k,(w,o) in f[3].items()}
                    env[[x[0] for x in env].index(en[0])]=(en[0],en[1],new); continue
            if av:
                t=s.r.choice(av); f=s.r.choice([f for f in s.fns if f[2]==t and any(pt==f[1] for _,nt,_ in env for _,pt in s.places(nt))])
                e,pr=s.build(f[1],env); n=f'b{i}'; s.st.append(f': ~ {t[0]} {n} ( {f[0]} {e} )'); env.append((n,t,{q:pr[o] for q,o in f[3].items()}))
        n,t,pr=env[-1]; p=s.r.choice(sorted(pr)); own=pr[p]
        j=own if s.r.random()<.5 else s.r.randrange(nv)
        s.st.append(f'= v{j} ( load 90 )'); s.st.append(f'( nurl_println_int ( first {s.read(n,p)} ) )'); s.st.append('^ 0')
        body='\n'.join('    '+x for x in m+s.st)
        return PRELUDE+'\n'.join(s.out)+'\n\n@ main → i {\n'+body+'\n}\n', own==j


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--count", type=int, default=2000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--base", metavar="REF|ROOT", help="another compiler to compare with")
    ap.add_argument("--keep", help="directory for the programs that are wrong and accepted, or right and refused")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 2)
    a = ap.parse_args()
    work = tempfile.mkdtemp(prefix="partfuzz.")
    try:
        sys.exit(run(a, work))
    finally:
        shutil.rmtree(work, ignore_errors=True)


def run(a, work):
    if a.base:
        a.base = os.path.abspath(a.base) if os.path.isdir(a.base + "/stdlib") else base_root(a.base, work)

    def ask(k):
        src, wrong = G(random.Random(f"{a.seed}:{k}")).prog()
        path = f"{work}/p{k}.nu"
        with open(path, "w") as f: f.write(src)
        ok, err = nurlc(ROOT, path)
        return k, wrong, ok, err, nurlc(a.base, path)[0] if a.base else None

    with ThreadPoolExecutor(a.jobs) as ex: said = list(ex.map(ask, range(a.count)))
    right = [x for x in said if not x[1]]
    holes = [x for x in said if x[1] and x[2]]
    refused = [x for x in right if not x[2]]
    print(f"partfuzz: {a.count} programs, seed {a.seed}: {len(said) - len(right)} wrong, {len(holes)} of them accepted; "
          f"{len(right)} right, {len(refused)} of them refused")
    new = holes
    if a.base:
        new = [x for x in holes if not x[4]]
        print(f"against the base: {len(new)} newly accepted and wrong, {sum(x[1] and x[4] and not x[2] for x in said)} wrong there "
              f"and refused now, {sum(bool(x[4]) for x in refused)} newly refused and right, "
              f"{sum(not x[4] for x in right if x[2])} refused there and taken now")
    for k, *_ in holes[:12]: print(f"  p{k}: accepted, and reads a view of what has gone")
    if a.keep:
        os.makedirs(a.keep, exist_ok=True)
        for k, wrong, *_ in holes + refused:
            shutil.copy(f"{work}/p{k}.nu", f"{a.keep}/{a.seed}_{'hole' if wrong else 'refused'}_p{k}.nu")
    # (Most right programs are accepted. Next to none is a fault of the generator, or a
    # compiler that refuses everything, and no holes in such a run say nothing.)
    if 2 * (len(right) - len(refused)) < len(right):
        print(f"partfuzz: {len(refused)} of {len(right)} right programs are refused; p{refused[0][0]}: {refused[0][3].splitlines()[0][:200]}")
        return 1
    return 1 if new else 0


if __name__ == "__main__":
    main()
