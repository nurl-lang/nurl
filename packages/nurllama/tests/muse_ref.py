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
        for L in range(self.nl):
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
