# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The muse-glimmer architecture (Muse Glimmer) in numpy, on a tiny random
model this script writes itself.

    make OUT.gguf TYPE [KEY=N …]    a model with random weights; TYPE f32, or q
                                    (the types a published Q8 file mixes: q8_0
                                    and f16 made from bf16), or odd (q, its FFN
                                    f16 that looks made from bf16 where nurllama
                                    looks, and is not); KEY=N changes the shape
                                    (CFG below)
    logits MODEL "id id …"          the last position's logits, one a line
    greedy MODEL "id id …" N        N greedy ids
    draft OUT.gguf                  a random DFlash draft model for it (CFG's shape)
    drafts MODEL DRAFT "id … idn"   the tokens that one drafts behind idn, the
                                    ids before it read by the model
    chat CHATS K OUT.json [TEMPLATE]
                                    conversation K of CHATS as the model's
                                    template renders it (its `want`, {DATE} for
                                    today; checked against TEMPLATE, the Jinja,
                                    when given); the request into OUT

The forward pass is written from llama.cpp's graph of the model
(src/models/muse-glimmer.cpp), in float64, and shares no code with nurllama.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nemochonk_ref import MERGES, Writer, bf16, byte_enc  # noqa: E402

CFG = dict(n_embd=512, n_layer=8, n_head=6, n_kv=2, head_dim=128, n_ff=768, window=24, period=4,
           eps=1e-5, base=500000.0, cap=20.0, scale=0.1961161345243454, ctx=8192)
SPECIAL = ['<|begin_of_text|>', '<|end_of_text|>', '<|eom|>', '<|eot|>', '<|start|>', '<|message|>', '<|image_start|>',
           '<|image_end|>', '<|patch|>']


def bf16_half(a):
    b = np.frombuffer(bf16(a), '<u2').astype('<u4') << 16
    return b.view('<f4').reshape(a.shape).astype('<f2')


class W16(Writer):
    """… with f16 tensors whose values are bf16's, as a file converted from a
    bf16 checkpoint has them."""

    def tensor(self, name, a, ty):
        if ty != 1:
            return super().tensor(name, a, ty)
        self.half(name, bf16_half(a))

    def odd(self, name, a):
        """f16 values no bf16 has, but for the 64 groups of 32 that
        lk_pbf_likely (pbf.nu) looks at."""
        h = bf16_half(a).view('<u2').copy()
        g = np.arange(h.size) // 32
        seen = np.isin(g, np.arange(64) * (h.size // 32) // 64)
        flat = h.reshape(-1)
        flat[~seen] |= 1
        self.half(name, h.view('<f2'))

    def half(self, name, h):
        import struct
        self.data += b'\0' * (-len(self.data) % 32)
        dims = h.shape[::-1]
        self.ti += self.s(name) + struct.pack('<I%dQIQ' % len(dims), len(dims), *dims, 1, len(self.data))
        self.nt += 1
        self.data += h.tobytes()


def make(path, kind, over):
    c = dict(CFG, **over)
    w = W16()
    A = 'muse-glimmer.'
    w.str('general.architecture', 'muse-glimmer')
    w.str('general.name', 'tiny muse-glimmer')
    w.u32(A + 'block_count', c['n_layer'])
    w.u32(A + 'context_length', c['ctx'])
    w.u32(A + 'embedding_length', c['n_embd'])
    w.u32(A + 'feed_forward_length', c['n_ff'])
    w.u32(A + 'attention.head_count', c['n_head'])
    w.u32(A + 'attention.head_count_kv', c['n_kv'])
    w.f32(A + 'rope.freq_base', c['base'])
    w.f32(A + 'attention.layer_norm_rms_epsilon', c['eps'])
    w.u32(A + 'attention.key_length', c['head_dim'])
    w.u32(A + 'attention.value_length', c['head_dim'])
    w.f32(A + 'final_logit_softcapping', c['cap'])
    w.f32(A + 'logit_scale', c['scale'])
    w.u32(A + 'attention.sliding_window', c['window'])
    slides = [(L + 1) % c['period'] != 0 for L in range(c['n_layer'])]
    w.arr(A + 'attention.sliding_window_pattern', 7, len(slides), bytes(slides))
    toks = byte_enc() + [m.replace(' ', '') for m in MERGES] + SPECIAL
    ns = len(toks) - len(SPECIAL)
    w.str('tokenizer.ggml.model', 'gpt2')
    w.str('tokenizer.ggml.pre', 'llama4')
    w.strs('tokenizer.ggml.tokens', toks)
    w.i32s('tokenizer.ggml.token_type', [1] * ns + [3] * len(SPECIAL))
    w.strs('tokenizer.ggml.merges', MERGES)
    w.u32('tokenizer.ggml.bos_token_id', ns)
    w.u32('tokenizer.ggml.eos_token_id', ns + 1)
    w.u32('tokenizer.ggml.eot_token_id', ns + 3)
    w.bool('tokenizer.ggml.add_bos_token', True)
    q8, f16 = (8, 1) if kind in ('q', 'odd') else (0, 0)
    rng = np.random.default_rng(7)
    ne, qd, kd, ff, nv = c['n_embd'], c['n_head'] * c['head_dim'], c['n_kv'] * c['head_dim'], c['n_ff'], len(toks)

    def mat(name, rows, cols, ty, s=1.0):
        a = rng.normal(0, s / np.sqrt(cols), (rows, cols))
        if kind == 'odd' and '.ffn_' in name:
            return w.odd(name, a)
        w.tensor(name, a, ty)

    def norm(name, n, at=1.0):
        w.tensor(name, at + rng.normal(0, 0.1, n), 0)

    mat('output.weight', nv, ne, f16, 20.0)
    norm('output_norm.weight', ne)
    mat('token_embd.weight', nv, ne, q8, 3.0)
    for L in range(c['n_layer']):
        b = 'blk.%d.' % L
        norm(b + 'attn_norm.weight', ne)
        mat(b + 'attn_q.weight', qd, ne, f16 if L % 4 == 3 else q8)
        mat(b + 'attn_k.weight', kd, ne, f16)
        mat(b + 'attn_v.weight', kd, ne, f16)
        mat(b + 'attn_output.weight', ne, qd, f16)
        mat(b + 'attn_gate.weight', qd, ne, f16, 2.0)
        w.tensor(b + 'attn_q_norm.weight', np.full(c['head_dim'], 2.5), 0)
        w.tensor(b + 'attn_k_norm.weight', np.ones(c['head_dim']), 0)
        norm(b + 'post_attention_norm.weight', ne, 0.5)
        norm(b + 'ffn_norm.weight', ne)
        mat(b + 'ffn_gate.weight', ff, ne, q8)
        mat(b + 'ffn_up.weight', ff, ne, q8)
        mat(b + 'ffn_down.weight', ne, ff, f16 if L < 2 else q8)
        norm(b + 'post_ffw_norm.weight', ne, 0.5)
    w.save(path)


DRAFT = dict(n_layer=2, n_head=4, n_kv=2, n_ff=512, block=16, topk=16, rank=32, ck=2, cg=16, window=40, taps=[1, 3, 6])


def make_draft(path):
    c, d = CFG, DRAFT
    w = W16()
    A = 'dflash.'
    ne, hd, nv = c['n_embd'], c['head_dim'], 256 + len(MERGES) + len(SPECIAL)
    w.str('general.architecture', 'dflash')
    for k, v in (('block_count', d['n_layer']), ('context_length', c['ctx']), ('embedding_length', ne), ('feed_forward_length', d['n_ff']),
                 ('attention.head_count', d['n_head']), ('attention.head_count_kv', d['n_kv']), ('attention.key_length', hd),
                 ('attention.value_length', hd), ('block_size', d['block']), ('conv_kernel_size', d['ck']), ('conv_group_size', d['cg']),
                 ('selector_rank', d['rank']), ('selector_top_k', d['topk']), ('attention.sliding_window', d['window'])):
        w.u32(A + k, v)
    w.bool(A + 'attention.causal', False)
    w.f32(A + 'rope.freq_base', c['base'])
    w.f32(A + 'attention.layer_norm_rms_epsilon', c['eps'])
    w.u32s(A + 'target_layers', d['taps'])
    w.u32('tokenizer.ggml.mask_token_id', nv - 1)
    rng = np.random.default_rng(11)

    def mat(name, rows, cols, s=1.0):
        w.tensor(name, rng.normal(0, s / np.sqrt(cols), (rows, cols)), 8)

    def norm(name, n):
        w.tensor(name, 1 + rng.normal(0, 0.1, n), 0)

    qd, kd, dyn = d['n_head'] * hd, d['n_kv'] * hd, 2 * d['ck'] * ne // d['cg']
    mat('fc.weight', ne, ne * len(d['taps']))
    norm('enc.output_norm.weight', ne)
    norm('output_norm.weight', ne)
    mat('selector_hidden.weight', d['rank'], ne, 3.0)
    mat('selector_predecessor.weight', nv, d['rank'], 6.0)
    mat('selector_successor.weight', nv, d['rank'], 6.0)
    for L in range(d['n_layer']):
        b = 'blk.%d.' % L
        for k in ('attn_norm', 'ffn_norm'):
            norm(b + k + '.weight', ne)
        for k in ('attn_q_norm', 'attn_k_norm'):
            norm(b + k + '.weight', hd)
        for k, r, n in (('attn_q', qd, ne), ('attn_k', kd, ne), ('attn_v', kd, ne), ('attn_output', ne, qd), ('ffn_gate', d['n_ff'], ne),
                        ('ffn_up', d['n_ff'], ne), ('ffn_down', ne, d['n_ff'])):
            mat(b + k + '.weight', r, n)
        for k in ('attn_conv', 'ffn_conv'):
            mat(b + k + '_proj.weight', dyn, ne, 0.3)
            w.tensor(b + k + '_base', rng.normal(0, 0.3, (2, d['ck'], ne)) + np.array([1, 0])[None, :, None], 0)
    w.save(path)


def drafts(model, path, ids):
    """DFlash 2, from llama.cpp's src/models/dflash.cpp and dflash2.cpp."""
    kv, ts, data = read(path)
    t = {n: decode(data, *x) for n, x in ts.items()}
    g = lambda k: kv['dflash.' + k]  # noqa: E731
    m, eps, hd, ne = model, g('attention.layer_norm_rms_epsilon'), g('attention.key_length'), g('embedding_length')
    nh, nkv, nb, win = g('attention.head_count'), g('attention.head_count_kv'), g('block_size'), g('attention.sliding_window')
    ck, cg, k = g('conv_kernel_size'), g('conv_group_size'), g('selector_top_k')
    n = len(ids) - 1
    m.logits(ids[:-1])
    feats = np.concatenate([m.inputs[L] for L in g('target_layers')], axis=1)

    def rms(x, w):
        return x / np.sqrt((x * x).mean(-1, keepdims=True) + eps) * w

    def rope(x, at):  # (the two halves of a head turn together)
        a = at[:, None] * g('rope.freq_base') ** (-np.arange(0, hd, 2) / hd)
        co, si = np.cos(a)[:, None], np.sin(a)[:, None]
        p, q = x[..., :hd // 2], x[..., hd // 2:]
        return np.concatenate([p * co - q * si, p * si + q * co], -1)

    def conv(h, dyn, base, side):
        co = np.repeat(dyn.reshape(len(h), 2, ck, ne // cg)[:, side], cg, -1) + base[side]
        return sum(co[:, a] * np.vstack([np.zeros((a, ne)), h[:len(h) - a]]) for a in range(ck))

    ctx = rms(feats @ t['fc.weight'].T, t['enc.output_norm.weight'])
    mask = kv['tokenizer.ggml.mask_token_id']
    x = m.t['token_embd.weight'][[ids[-1]] + [mask] * (nb - 1)]
    at = np.arange(n, n + nb)
    lo = max(0, n - win + 1)
    for L in range(g('block_count')):
        w = lambda s: t['blk.%d.%s' % (L, s)]  # noqa: E731,B023
        keys = lambda h, p: rope(rms((h @ w('attn_k.weight').T).reshape(len(h), nkv, hd), w('attn_k_norm.weight')), p)  # noqa: E731,B023
        vals = lambda h: (h @ w('attn_v.weight').T).reshape(len(h), nkv, hd)  # noqa: E731,B023
        h = rms(x, w('attn_norm.weight'))
        dyn = h @ w('attn_conv_proj.weight').T
        h = conv(h, dyn, w('attn_conv_base'), 0)
        q = rope(rms((h @ w('attn_q.weight').T).reshape(nb, nh, hd), w('attn_q_norm.weight')), at)
        kk = np.concatenate([keys(ctx, np.arange(n))[lo:], keys(h, at)]).repeat(nh // nkv, 1)
        vv = np.concatenate([vals(ctx)[lo:], vals(h)]).repeat(nh // nkv, 1)
        s = np.einsum('ihd,jhd->hij', q, kk) / np.sqrt(hd)
        s = np.exp(s - s.max(-1, keepdims=True))
        a = np.einsum('hij,jhd->ihd', s / s.sum(-1, keepdims=True), vv).reshape(nb, -1) @ w('attn_output.weight').T
        x = x + conv(a, dyn, w('attn_conv_base'), 1)
        h = rms(x, w('ffn_norm.weight'))
        dyn = h @ w('ffn_conv_proj.weight').T
        h = conv(h, dyn, w('ffn_conv_base'), 0)
        u = h @ w('ffn_gate.weight').T
        x = x + conv((u / (1 + np.exp(-u)) * (h @ w('ffn_up.weight').T)) @ w('ffn_down.weight').T, dyn, w('ffn_conv_base'), 1)
    h = rms(x, t['output_norm.weight'])
    logits, gate = h @ m.t['output.weight'].T, h @ t['selector_hidden.weight'].T
    out, prev = [], ids[-1]
    for r in range(1, nb):
        c = np.argsort(-logits[r], kind='stable')[:k]
        s = logits[r][c] + t['selector_successor.weight'][c] @ (t['selector_predecessor.weight'][prev] * gate[r])
        prev = int(c[s.argmax()])
        out.append(prev)
    return out


class Model:
    def __init__(self, path):
        kv, ts, data = read(path)
        g = lambda k: kv['muse-glimmer.' + k]  # noqa: E731
        self.nl, self.nh, self.nkv = g('block_count'), g('attention.head_count'), g('attention.head_count_kv')
        self.hd, self.eps, self.base = g('attention.key_length'), g('attention.layer_norm_rms_epsilon'), g('rope.freq_base')
        self.cap, self.scale, self.win = g('final_logit_softcapping'), g('logit_scale'), g('attention.sliding_window')
        self.slides = g('attention.sliding_window_pattern')
        self.t = {n: decode(data, *x) for n, x in ts.items()}

    def rms(self, x, w=1.0, eps=None):
        return x / np.sqrt((x * x).mean(-1, keepdims=True) + (self.eps if eps is None else eps)) * w

    def rope(self, x):
        n, _, d = x.shape
        a = np.arange(n)[:, None] * self.base ** (-np.arange(0, d, 2) / d)
        c, s = np.cos(a)[:, None], np.sin(a)[:, None]
        y = np.empty_like(x)
        y[..., 0::2] = x[..., 0::2] * c - x[..., 1::2] * s
        y[..., 1::2] = x[..., 0::2] * s + x[..., 1::2] * c
        return y

    def logits(self, ids):
        t, n = self.t, len(ids)
        x = self.rms(t['token_embd.weight'][ids])
        at = np.arange(n)
        self.inputs = []
        for L in range(self.nl):
            self.inputs.append(x)
            w = lambda k: t['blk.%d.%s.weight' % (L, k)]  # noqa: E731,B023
            h = self.rms(x, w('attn_norm'))
            q = self.rms((h @ w('attn_q').T).reshape(n, self.nh, self.hd), w('attn_q_norm'))
            k = self.rms((h @ w('attn_k').T).reshape(n, self.nkv, self.hd), w('attn_k_norm'))
            if self.slides[L]:  # (the layers that see everything do not rotate)
                q, k = self.rope(q), self.rope(k)
            v = (h @ w('attn_v').T).reshape(n, self.nkv, self.hd)
            r = self.nh // self.nkv
            k, v = np.repeat(k, r, 1), np.repeat(v, r, 1)
            s = np.einsum('ihd,jhd->hij', q, k) / np.sqrt(self.hd)
            see = at[None, :] <= at[:, None]
            if self.slides[L]:
                see &= at[:, None] - at[None, :] < self.win
            s = np.where(see, s, -np.inf)
            s = np.exp(s - s.max(-1, keepdims=True))
            s /= s.sum(-1, keepdims=True)
            a = np.einsum('hij,jhd->ihd', s, v).reshape(n, -1)
            a = a / (1 + np.exp(-(h @ w('attn_gate').T)))
            x = x + self.rms(a @ w('attn_output').T, w('post_attention_norm'), 1e-8)
            h = self.rms(x, w('ffn_norm'))
            g = h @ w('ffn_gate').T
            f = (g / (1 + np.exp(-g)) * (h @ w('ffn_up').T)) @ w('ffn_down').T
            x = x + self.rms(f, w('post_ffw_norm'), 1e-8)
        y = self.rms(x[-1], t['output_norm.weight']) @ t['output.weight'].T * self.scale
        return self.cap * np.tanh(y / self.cap)


def decode(data, dims, ty, off):
    n = int(np.prod(dims))
    shape = dims[::-1]
    if ty == 0:
        return np.frombuffer(data, '<f4', n, off).reshape(shape).astype(np.float64)
    if ty == 1:
        return np.frombuffer(data, '<f2', n, off).reshape(shape).astype(np.float64)
    if ty == 8:
        b = np.frombuffer(data, np.uint8, n // 32 * 34, off).reshape(-1, 34)
        d = b[:, :2].copy().view('<f2').astype(np.float64)
        return (b[:, 2:].view(np.int8) * d).reshape(shape)
    raise SystemExit('type %d' % ty)


def read(path):
    """The metadata, name → (dims, type, offset), and the file."""
    import struct
    raw = open(path, 'rb').read()
    at = 0

    def take(f):
        nonlocal at
        v = struct.unpack_from('<' + f, raw, at)
        at += struct.calcsize('<' + f)
        return v[0]

    def text():
        nonlocal at
        n = take('Q')
        at += n
        return raw[at - n:at].decode()

    def value(ty):
        if ty == 8:
            return text()
        if ty == 9:
            sub, n = take('I'), take('Q')
            return [value(sub) for _ in range(n)]
        return take({4: 'I', 5: 'i', 6: 'f', 7: '?'}[ty])

    take('I'), take('I')
    nt, nkv = take('Q'), take('Q')
    kv = {}
    for _ in range(nkv):
        k = text()
        kv[k] = value(take('I'))
    ts = {}
    for _ in range(nt):
        name = text()
        dims = [take('Q') for _ in range(take('I'))]
        ty = take('I')
        ts[name] = (dims, ty, take('Q'))
    base = (at + 31) // 32 * 32
    return kv, {n: (d, t, o + base) for n, (d, t, o) in ts.items()}, raw


def chat(path, k, out, tpl=None):
    import datetime
    import json
    c = json.load(open(path))[k]
    want = c.pop('want', '')
    today = datetime.date.today().isoformat()
    json.dump(c, open(out, 'w'), ensure_ascii=False)
    if tpl:
        got = render(open(tpl).read(), c, today)
        if got != want.replace('{DATE}', today):
            raise SystemExit('the template gives %r' % got.replace(today, '{DATE}'))
    sys.stdout.write(want.replace('{DATE}', today))


def render(tpl, c, today):
    """The request as HF's apply_chat_template renders it, less the BOS."""
    import json

    import jinja2
    from jinja2.ext import Extension
    from jinja2.sandbox import ImmutableSandboxedEnvironment

    class Generation(Extension):
        tags = {'generation'}

        def parse(self, parser):
            n = next(parser.stream).lineno
            return jinja2.nodes.Scope(parser.parse_statements(['name:endgeneration'], drop_needle=True)).set_lineno(n)

    env = ImmutableSandboxedEnvironment(trim_blocks=True, lstrip_blocks=True, extensions=[Generation, 'jinja2.ext.loopcontrols'])
    env.filters['tojson'] = lambda x: json.dumps(x, ensure_ascii=False)

    def refuse(m):
        raise jinja2.TemplateError(m)
    env.globals['raise_exception'] = refuse
    msgs = json.loads(json.dumps(c['messages']))
    for m in msgs:
        for t in m.get('tool_calls', []):
            t['function']['arguments'] = json.loads(t['function']['arguments'])
    kw = {k: c[k] for k in ('tools', 'reasoning_effort') if k in c}
    return env.from_string(tpl).render(messages=msgs, bos_token='', add_generation_prompt=True, current_date=today, **kw)


def main():
    a = sys.argv
    if a[1] == 'chat':
        return chat(a[2], int(a[3]), *a[4:])
    if a[1] == 'make':
        return make(a[2], a[3], {k: int(v) for k, v in (x.split('=') for x in a[4:])})
    if a[1] == 'draft':
        return make_draft(a[2])
    if a[1] == 'drafts':
        return print(*drafts(Model(a[2]), a[3], [int(x) for x in a[4].split()]))
    m, ids = Model(a[2]), [int(x) for x in a[3].split()]
    if a[1] == 'logits':
        print('\n'.join('%.9g' % v for v in m.logits(ids)))
    else:
        out = []
        for _ in range(int(a[4])):
            out.append(int(m.logits(ids + out).argmax()))
        print(*out)


if __name__ == '__main__':
    main()
