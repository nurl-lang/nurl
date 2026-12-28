# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The nemochonk architecture (Mistral's NemoChonk) in numpy, on a tiny
random model this script writes itself.

    make OUT.gguf TYPE [mtp.gguf [KEY=N …]]
                                    a model with random weights; TYPE f32, or
                                    q (projections q8_0, experts mxfp4, as
                                    the published files are); with a second
                                    path, its MTP block in a file of its own;
                                    KEY=N changes the shape (CFG below);
                                    chat=1: with Mistral's chat template;
                                    mix=1 or 2: every other layer's experts
                                    q8_0, the odd or the even ones
    logits MODEL "id id …"          the last position's logits, one a line
    greedy MODEL "id id …" N        N greedy ids
    mtplogits MODEL MTP "id … idn"  the MTP block's logits: the trunk reads
                                    ids up to id n-1, the block every row
                                    paired with the id after it
    mmproj OUT.gguf                 a Pixtral projector for it with random
                                    weights (bf16 matrices, f32 the rest)
    picture W H MODE OUT.png        an image (MODE rgb or rgba)
    vision MMPROJ W H MODE MAX      that image through the projector's tower,
                                    at most MAX tokens of it: the grid, then
                                    the tokens' rows, a value a line
    see2 MODEL MMPROJ "id … id" N   … whose two [IMG] are a 100 x 60 rgb image
                                    and a 300 x 200 rgba one, in this order
    see MODEL MMPROJ W H MODE "id … id" N
                                    N greedy ids behind a prompt whose first
                                    [IMG] is that image (another is a word)
    chat CHATS K OUT.json [TEMPLATE]
                                    conversation K of CHATS as the model's
                                    template renders it (its `want`; checked
                                    against TEMPLATE, the Jinja, when given);
                                    the request into OUT

The forward pass is written from the published description of the model and
llama.cpp's graph of it (src/models/nemochonk.cpp), in float64, one position at
a time through the recurrent mixer. It shares no code with nurllama but the
GGUF block decoders of packages/gguf/tests/kquant_ref.py, which are
independent of NURL.
"""
import os
import struct
import sys

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'gguf', 'tests'))
import kquant_ref  # noqa: E402

# ── the tiny model ──────────────────────────────────────────────────────
# (dk 128, dv 64 and three streams are what llama.cpp reads the architecture
# with, so it can run this file too; more than 256 experts, more query heads
# than one warp takes, a budget a short prompt is past)
CFG = dict(n_embd=256, layers=['M-', 'ME', '*E', 'M', 'ME', '*E', 'M-'], n_head=12, head_dim=128, n_ff=512,
           n_exp=300, n_used=5, ff_exp=128, latent=128, scale=1.7, idx_h=4, idx_d=64, topk=24,
           groups=2, dk=128, dv=64, r=3, kconv=4, hc=3, ctx=8192, mix=0, chat=0, clamp=16.0, eps=1e-5, idx_eps=1e-6)
SPECIAL = ['<unk>', '<s>', '</s>', '[INST]', '[/INST]', '[AVAILABLE_TOOLS]', '[/AVAILABLE_TOOLS]', '[TOOL_RESULTS]',
           '[/TOOL_RESULTS]', '[TOOL_CALLS]', '[IMG]', '<pad>', '[IMG_BREAK]', '[IMG_END]', '[SYSTEM_PROMPT]',
           '[/SYSTEM_PROMPT]', '[ARGS]', '[THINK]', '[/THINK]', '[MODEL_SETTINGS]', '[/MODEL_SETTINGS]']
MERGES = ['Ġ t', 'h e', 'Ġt he', 'i n', 'Ġ a', 'o n', 'e r', 'r e', 'Ġ s', 'n d', 'Ġa nd', 'in g', '1 2', '12 3', 'a t', 'e n',
          'o r', 'Ġ c', 'Ġ p', 'i s', 'Ġ in', 'o f', 'Ġ of', 'Ġ is', 'Ġ E', 'C a', 'l l']


def byte_enc():
    keep = list(range(33, 127)) + list(range(161, 173)) + list(range(174, 256))
    out, n = {}, 0
    for b in range(256):
        if b in keep:
            out[b] = chr(b)
        else:
            out[b] = chr(256 + n)
            n += 1
    return [out[b] for b in range(256)]


def q8_0(a):
    x = a.astype(np.float32).reshape(-1, 32)
    d = (np.abs(x).max(axis=1) / 127.0).astype(np.float32)
    inv = np.where(d > 0, 1.0 / np.where(d > 0, d, 1), 0).astype(np.float32)
    q = np.trunc(x * inv[:, None] + np.copysign(0.5, x)).clip(-128, 127).astype(np.int8)
    out = np.zeros((x.shape[0], 34), dtype=np.uint8)
    out[:, :2] = d.astype('<f2').view(np.uint8).reshape(-1, 2)
    out[:, 2:] = q.view(np.uint8)
    return out.tobytes()


def mxfp4(a):
    x = a.astype(np.float64).reshape(-1, 32)
    vals = np.array([0, 1, 2, 3, 4, 6, 8, 12], dtype=np.float64)
    amax = np.abs(x).max(axis=1)
    e = np.where(amax > 0, np.ceil(np.log2(np.where(amax > 0, amax, 1) / 12.0)) + 128, 0).clip(0, 254).astype(int)
    d = np.ldexp(1.0, e - 128)
    m = np.abs(x) / d[:, None]
    k = np.abs(m[:, :, None] - vals[None, None, :]).argmin(axis=2)
    nib = (k + np.where(x < 0, 8, 0)).astype(np.uint8)
    out = np.zeros((x.shape[0], 17), dtype=np.uint8)
    out[:, 0] = e
    out[:, 1:] = nib[:, :16] | (nib[:, 16:] << 4)
    return out.tobytes()


def bf16(a):
    return (a.astype('<f4').view('<u4') >> 16).astype('<u2').tobytes()


class Writer:
    def __init__(self):
        self.kv, self.nkv, self.ti, self.nt, self.data = b'', 0, b'', 0, bytearray()

    @staticmethod
    def s(x):
        b = x.encode()
        return struct.pack('<Q', len(b)) + b

    def add(self, k, vt, raw):
        self.kv += self.s(k) + struct.pack('<I', vt) + raw
        self.nkv += 1

    def u32(self, k, v): self.add(k, 4, struct.pack('<I', v))
    def f32(self, k, v): self.add(k, 6, struct.pack('<f', v))
    def bool(self, k, v): self.add(k, 7, struct.pack('<?', v))
    def str(self, k, v): self.add(k, 8, self.s(v))
    def arr(self, k, vt, items, raw): self.add(k, 9, struct.pack('<IQ', vt, items) + raw)
    def u32s(self, k, v): self.arr(k, 4, len(v), struct.pack('<%dI' % len(v), *v))
    def i32s(self, k, v): self.arr(k, 5, len(v), struct.pack('<%di' % len(v), *v))
    def f32s(self, k, v): self.arr(k, 6, len(v), struct.pack('<%df' % len(v), *v))
    def strs(self, k, v): self.arr(k, 8, len(v), b''.join(self.s(x) for x in v))

    def tensor(self, name, a, ty):
        raw = a.astype('<f4').tobytes() if ty == 0 else q8_0(a) if ty == 8 else bf16(a) if ty == 30 else mxfp4(a)
        self.data += b'\0' * (-len(self.data) % 32)
        dims = a.shape[::-1]
        self.ti += self.s(name) + struct.pack('<I%dQIQ' % len(dims), len(dims), *dims, ty, len(self.data))
        self.nt += 1
        self.data += raw

    def save(self, path):
        head = b'GGUF' + struct.pack('<IQQ', 3, self.nt, self.nkv) + self.kv + self.ti
        with open(path, 'wb') as f:
            f.write(head + b'\0' * (-len(head) % 32) + self.data)


def header(w, c, mtp):
    A = 'nemochonk'
    nl = len(c['layers'])
    kinds = c['layers'] + (['*E'] if mtp else [])
    w.str('general.architecture', A)
    w.str('general.name', 'tiny nemochonk')
    w.u32(A + '.block_count', len(kinds))
    w.u32(A + '.context_length', c['ctx'])
    w.u32(A + '.embedding_length', c['n_embd'])
    w.u32s(A + '.feed_forward_length', [c['n_ff'] if '-' in k else 0 for k in kinds])
    w.u32(A + '.attention.head_count', c['n_head'])
    w.u32s(A + '.attention.head_count_kv', [1 if '*' in k else 0 for k in kinds])
    w.f32(A + '.attention.layer_norm_rms_epsilon', c['eps'])
    w.f32(A + '.attention.layer_norm_epsilon', c['idx_eps'])
    w.u32(A + '.attention.key_length', c['head_dim'])
    w.u32(A + '.attention.value_length', c['head_dim'])
    if mtp:
        w.u32(A + '.nextn_predict_layers', 1)
    w.u32(A + '.expert_count', c['n_exp'])
    w.u32(A + '.expert_used_count', c['n_used'])
    w.u32(A + '.expert_shared_count', 1)
    w.u32s(A + '.expert_feed_forward_length', [c['ff_exp'] if 'E' in k else 0 for k in kinds])
    w.f32(A + '.expert_weights_scale', c['scale'])
    w.bool(A + '.expert_weights_norm', True)
    w.u32(A + '.expert_gating_func', 2)
    w.u32(A + '.moe_latent_size', c['latent'])
    w.u32(A + '.attention.indexer.head_count', c['idx_h'])
    w.u32(A + '.attention.indexer.key_length', c['idx_d'])
    w.u32(A + '.attention.indexer.top_k', c['topk'])
    w.u32(A + '.ssm.conv_kernel', c['kconv'])
    w.u32(A + '.ssm.group_count', c['groups'])
    w.u32(A + '.ssm.state_size', c['dk'])
    w.u32(A + '.ssm.time_step_rank', c['groups'])
    w.u32(A + '.ssm.inner_size', c['groups'] * c['dv'])
    w.str(A + '.router_bias_space', 'score')
    w.u32(A + '.hyper_connection.count', c['hc'])
    enc = byte_enc()
    toks = SPECIAL + enc + [m.replace(' ', '') for m in MERGES]
    w.str('tokenizer.ggml.model', 'gpt2')
    w.str('tokenizer.ggml.pre', 'tekken-num3')
    w.strs('tokenizer.ggml.tokens', toks)
    w.f32s('tokenizer.ggml.scores', [-1000.0] * len(toks))
    w.i32s('tokenizer.ggml.token_type', [3] * len(SPECIAL) + [1] * (len(toks) - len(SPECIAL)))
    w.strs('tokenizer.ggml.merges', MERGES)
    w.u32('tokenizer.ggml.bos_token_id', 1)
    w.u32('tokenizer.ggml.eos_token_id', 2)
    w.u32('tokenizer.ggml.unknown_token_id', 0)
    w.bool('tokenizer.ggml.add_bos_token', True)
    w.bool('tokenizer.ggml.add_eos_token', False)
    if c['chat']:
        # (nurllama has the dialect built in and knows it by this)
        w.str('tokenizer.chat_template', "{{- '[MODEL_SETTINGS]' -}}")
    return len(toks), nl


def layer(w, rng, c, L, kind, ty, tx, mtp=False):
    n, h, dk, dv, r = c['n_embd'], c['groups'], c['dk'], c['dv'], c['r']
    B = 'blk.%d.' % L

    def lin(name, rows, cols, g=1.0, t=None):
        w.tensor(B + name + '.weight', rng.normal(0, g / np.sqrt(cols), (rows, cols)), ty if t is None else t)

    def gain(name, k, m=1.0, s=0.1):
        w.tensor(B + name, rng.normal(m, s, k), 0)

    def streams(part, mix=True):
        w.tensor(B + 'hc_%s_read.weight' % part, 1 / (1 + np.exp(-rng.normal(0, 1, c['hc']))), 0)
        if mix:
            w.tensor(B + 'hc_%s_write.weight' % part, 2 / (1 + np.exp(-rng.normal(0, 1, c['hc']))), 0)
            m = np.diag(1 - 0.1 / (1 + np.exp(-rng.normal(0, 1, c['hc']))))
            w.tensor(B + 'hc_%s_mix.weight' % part, m, 0)

    gain('attn_norm.weight', n)
    if not mtp:
        streams('attn')
    if 'M' in kind:
        cdim = h * dk * (1 + r) + r * h * dv
        lin('attn_q', h * dk, n)
        lin('attn_k', r * h * dk, n)
        lin('attn_v', r * h * dv, n)
        lin('attn_gate', h * dv, n)
        lin('attn_output', n, h * dv)
        lin('ssm_beta', r * h, n)
        lin('ssm_alpha', h, n)
        w.tensor(B + 'ssm_conv1d.weight', rng.normal(0, 0.5, (cdim, c['kconv'])), 0)
        gain('ssm_dt.bias', h, 0.0, 1.0)
        w.tensor(B + 'ssm_a.weight', -np.exp(rng.normal(-2.5, 1, h)), 0)
        gain('ssm_norm.weight', h * dv)
    else:
        q, k = c['n_head'] * c['head_dim'], c['head_dim']
        lin('attn_q', q, n, 4.0)
        lin('attn_k', k, n, 4.0)
        lin('attn_v', k, n)
        lin('attn_output', n, q)
        d, ih = c['idx_d'], c['idx_h']
        lin('indexer.attn_q_b', ih * d, n)
        lin('indexer.attn_k', d, n)
        lin('indexer.proj', ih, n, 1.0, 0)
        gain('indexer.q_norm.weight', n)
        gain('indexer.q_norm.bias', n, 0.0)
        gain('indexer.k_norm.weight', d)
        gain('indexer.k_norm.bias', d, 0.0)
    if len(kind) == 1:
        return
    gain('ffn_norm.weight', n)
    if not mtp:
        streams('ffn')
    if '-' in kind:
        lin('ffn_up', c['n_ff'], n)
        lin('ffn_down', n, c['n_ff'])
        return
    f, d, x = c['ff_exp'], c['latent'], c['n_exp']
    if not mtp:
        streams('moe', False)
    gain('ffn_pre_exp_norm.weight', n)
    lin('ffn_gate_inp', x, n, 3.0, 0)
    w.tensor(B + 'exp_probs_b.bias', rng.normal(0, 0.05, x), 0)
    lin('ffn_latent_down', d, n)
    lin('ffn_latent_up', n, d)
    gain('ffn_routed_norm.weight', d)
    w.tensor(B + 'ffn_up_exps.weight', rng.normal(0, 1 / np.sqrt(d), (x, f, d)), tx)
    w.tensor(B + 'ffn_down_exps.weight', rng.normal(0, 1 / np.sqrt(f), (x, d, f)), tx)
    lin('ffn_up_shexp', f, n)
    lin('ffn_down_shexp', n, f)


def make(path, kind, mtp=None):
    c = CFG
    rng = np.random.default_rng(1480)
    ty, tx = (0, 0) if kind == 'f32' else (8, 39)
    w = Writer()
    nv, nl = header(w, c, False)
    n = c['n_embd']
    emb = rng.normal(0, 1, (nv, n))
    out = rng.normal(0, 1 / np.sqrt(n), (nv, n))
    w.tensor('token_embd.weight', emb, ty)
    w.tensor('output.weight', out, ty)
    w.tensor('output_norm.weight', rng.normal(1, 0.1, n), 0)
    w.tensor('hc_head_read.weight', 1 / (1 + np.exp(-rng.normal(0, 1, c['hc']))), 0)
    for L, k in enumerate(c['layers']):
        layer(w, rng, c, L, k, ty, 8 if c['mix'] and tx and L % 2 == c['mix'] % 2 else tx)
    w.save(path)
    if mtp:
        w = Writer()
        header(w, c, True)
        w.tensor('token_embd.weight', emb, ty)
        w.tensor('output.weight', out, ty)
        layer(w, rng, c, nl, '*E', ty, tx, True)
        B = 'blk.%d.nextn.' % nl
        w.tensor(B + 'eh_proj.weight', rng.normal(0, 1 / np.sqrt(2 * n), (n, 2 * n)), ty)
        for g in ('enorm', 'hnorm', 'shared_head_norm'):
            w.tensor(B + g + '.weight', rng.normal(1, 0.1, n), 0)
        w.save(mtp)


# ── the forward pass ────────────────────────────────────────────────────
def read_kv(path):
    raw = open(path, 'rb').read(1 << 26)
    off = 8
    _nt, nkv = struct.unpack_from('<QQ', raw, off)
    off += 16
    fmt = {0: 'B', 1: 'b', 2: 'H', 3: 'h', 4: 'I', 5: 'i', 6: 'f', 7: '?', 10: 'Q', 11: 'q', 12: 'd'}

    def rs(o):
        n = struct.unpack_from('<Q', raw, o)[0]
        return raw[o + 8:o + 8 + n].decode('utf-8', 'replace'), o + 8 + n
    kv = {}
    for _ in range(nkv):
        k, off = rs(off)
        vt = struct.unpack_from('<I', raw, off)[0]
        off += 4
        if vt == 8:
            v, off = rs(off)
        elif vt == 9:
            at, cnt = struct.unpack_from('<IQ', raw, off)
            off += 12
            if at == 8:
                v = []
                for _ in range(cnt):
                    x, off = rs(off)
                    v.append(x)
            else:
                v = list(struct.unpack_from('<%d%s' % (cnt, fmt[at]), raw, off))
                off += struct.calcsize('<%d%s' % (cnt, fmt[at]))
        else:
            v = struct.unpack_from('<' + fmt[vt], raw, off)[0]
            off += struct.calcsize('<' + fmt[vt])
        kv[k] = v
    return kv


class Model:
    def __init__(self, path):
        self.kv = {k.split('.', 1)[1] if k.startswith('nemochonk.') else k: v for k, v in read_kv(path).items()}
        data, doff, infos = kquant_ref.read_gguf(path)
        self.t = {}
        for nm, dims, ty, rel in infos:
            cnt = int(np.prod(dims))
            if ty == 0:
                a = np.frombuffer(bytes(data[doff + rel:doff + rel + 4 * cnt]), dtype='<f4')
            else:
                nb = cnt // kquant_ref.BLK[ty] * kquant_ref.BSZ[ty]
                a = kquant_ref.DEQ[ty](bytes(data[doff + rel:doff + rel + nb]), cnt)
            self.t[nm] = a.astype(np.float64).reshape(dims[::-1])
        self.eps = self.kv['attention.layer_norm_rms_epsilon']
        self.states = {}

    def w(self, L, name, suffix='.weight'):
        return self.t['blk.%d.%s%s' % (L, name, suffix)]

    def has(self, L, name):
        return 'blk.%d.%s.weight' % (L, name) in self.t

    def rms(self, x, g):
        return x / np.sqrt((x * x).mean(-1, keepdims=True) + self.eps) * g

    def lnorm(self, x, L, name):
        e = self.kv['attention.layer_norm_epsilon']
        x = x - x.mean(-1, keepdims=True)
        return x / np.sqrt((x * x).mean(-1, keepdims=True) + e) * self.w(L, name) + self.w(L, name, '.bias')

    @staticmethod
    def act(x):
        c = CFG['clamp']
        return np.maximum(c * np.tanh(x / c), 0) ** 2

    def gdp(self, x, L):
        kv = self.kv
        h, dk = kv['ssm.group_count'], kv['ssm.state_size']
        dv = kv['ssm.inner_size'] // h
        K = kv['ssm.conv_kernel']
        q, k, v = (x @ self.w(L, 'attn_' + n).T for n in 'qkv')
        r = k.shape[1] // (h * dk)
        cat = np.concatenate([q, k, v], axis=1)
        T, C = cat.shape
        pad = np.concatenate([np.zeros((K - 1, C)), cat])
        cw = self.w(L, 'ssm_conv1d')
        y = sum(pad[j:j + T] * cw[:, j] for j in range(K))
        y = y / (1 + np.exp(-y))
        q = y[:, :h * dk].reshape(T, h, dk)
        k = y[:, h * dk:h * dk * (1 + r)].reshape(T, r, h, dk)
        v = y[:, h * dk * (1 + r):].reshape(T, r, h, dv)
        q = q / np.sqrt((q * q).sum(-1, keepdims=True) + 1e-6) / np.sqrt(dk)
        k = k / np.sqrt((k * k).sum(-1, keepdims=True) + 1e-6)
        beta = 1 / (1 + np.exp(-(x @ self.w(L, 'ssm_beta').T))).reshape(T, r, h)
        g = np.logaddexp(0, x @ self.w(L, 'ssm_alpha').T + self.t['blk.%d.ssm_dt.bias' % L]) * self.w(L, 'ssm_a')
        if kv.get('ssm.decay_min', 0) < 0:
            g = np.maximum(g, kv['ssm.decay_min'])
        S = np.zeros((h, dk, dv))
        out = np.zeros((T, h, dv))
        for t in range(T):
            S = S * np.exp(g[t])[:, None, None]
            for u in range(r):
                d = (v[t, u] - np.einsum('hij,hi->hj', S, k[t, u])) * beta[t, u][:, None]
                S = S + k[t, u][:, :, None] * d[:, None, :]
            out[t] = np.einsum('hij,hi->hj', S, q[t])
        z = x @ self.w(L, 'attn_gate').T
        out = out.reshape(T, h * dv) * (z / (1 + np.exp(-z)))
        o = out.reshape(T, h, dv)
        o = (o / np.sqrt((o * o).mean(-1, keepdims=True) + self.eps)).reshape(T, h * dv)
        return (o * self.w(L, 'ssm_norm')) @ self.w(L, 'attn_output').T

    def mqa(self, x, L):
        kv = self.kv
        T = x.shape[0]
        nh, hd = kv['attention.head_count'], kv['attention.key_length']
        q = (x @ self.w(L, 'attn_q').T).reshape(T, nh, hd)
        k = x @ self.w(L, 'attn_k').T
        v = x @ self.w(L, 'attn_v').T
        s = np.einsum('thd,ud->thu', q, k) / np.sqrt(hd)
        mask = np.tril(np.ones((T, T), dtype=bool))
        topk = kv['attention.indexer.top_k']
        if T > topk:
            ih, d = kv['attention.indexer.head_count'], kv['attention.indexer.key_length']
            ik = self.lnorm(x @ self.w(L, 'indexer.attn_k').T, L, 'indexer.k_norm')
            iq = (self.lnorm(x, L, 'indexer.q_norm') @ self.w(L, 'indexer.attn_q_b').T).reshape(T, ih, d)
            iw = x @ self.w(L, 'indexer.proj').T / np.sqrt(d * ih)
            sc = np.einsum('thu,th->tu', np.maximum(np.einsum('thd,ud->thu', iq, ik), 0), iw)
            for t in range(topk, T):
                keep = np.argsort(-sc[t, :t + 1], kind='stable')[:topk]
                mask[t] = False
                mask[t, keep] = True
        s = np.where(mask[:, None, :], s, -np.inf)
        s = np.exp(s - s.max(-1, keepdims=True))
        s = s / s.sum(-1, keepdims=True)
        return np.einsum('thu,ud->thd', s, v).reshape(T, nh * hd) @ self.w(L, 'attn_output').T

    def moe(self, x, routed, L):
        kv = self.kv
        logit = routed @ self.w(L, 'ffn_gate_inp').T
        p = 1 / (1 + np.exp(-logit))
        pick = np.argsort(-(p + self.t['blk.%d.exp_probs_b.bias' % L]), axis=1, kind='stable')[:, :kv['expert_used_count']]
        lat = routed @ self.w(L, 'ffn_latent_down').T
        up, dn = self.w(L, 'ffn_up_exps'), self.w(L, 'ffn_down_exps')
        out = np.zeros_like(lat)
        for t in range(x.shape[0]):
            wt = p[t, pick[t]]
            wt = wt / wt.sum() * kv['expert_weights_scale']
            for e, a in zip(pick[t], wt):
                out[t] += a * (dn[e] @ self.act(up[e] @ lat[t]))
        out = self.rms(out, self.w(L, 'ffn_routed_norm')) @ self.w(L, 'ffn_latent_up').T
        return out + self.act(x @ self.w(L, 'ffn_up_shexp').T) @ self.w(L, 'ffn_down_shexp').T

    def hidden(self, ids, seen=None):
        x = self.t['token_embd.weight'][ids].copy()
        if seen is not None:
            x[[k for k, i in enumerate(ids) if i == IMG][:len(seen)]] = seen
        hc = self.kv['hyper_connection.count']
        s = np.repeat(x[:, None, :], hc, axis=1)

        def read(w, g):
            return self.rms(np.einsum('s,tsn->tn', w, s), g)
        for L in range(self.kv['block_count']):
            routed = read(self.w(L, 'hc_moe_read'), self.w(L, 'ffn_pre_exp_norm')) if self.has(L, 'hc_moe_read') else None
            x = read(self.w(L, 'hc_attn_read'), self.w(L, 'attn_norm'))
            u = self.mqa(x, L) if self.kv['attention.head_count_kv'][L] else self.gdp(x, L)
            s = np.einsum('os,tsn->ton', self.w(L, 'hc_attn_mix'), s) + self.w(L, 'hc_attn_write')[None, :, None] * u[:, None, :]
            if not self.has(L, 'ffn_norm'):
                continue
            x = read(self.w(L, 'hc_ffn_read'), self.w(L, 'ffn_norm'))
            u = self.moe(x, routed, L) if routed is not None else self.act(x @ self.w(L, 'ffn_up').T) @ self.w(L, 'ffn_down').T
            s = np.einsum('os,tsn->ton', self.w(L, 'hc_ffn_mix'), s) + self.w(L, 'hc_ffn_write')[None, :, None] * u[:, None, :]
        return read(self.t['hc_head_read.weight'], self.t['output_norm.weight'])

    def logits(self, ids, seen=None):
        return self.hidden(ids, seen)[-1] @ self.t['output.weight'].T

    def mtp_logits(self, h, nxt):
        L = self.kv['block_count'] - 1
        e = self.rms(self.t['token_embd.weight'][nxt], self.w(L, 'nextn.enorm'))
        h = self.rms(h, self.w(L, 'nextn.hnorm'))
        x = np.concatenate([e, h], axis=1) @ self.w(L, 'nextn.eh_proj').T
        res = x + self.mqa(self.rms(x, self.w(L, 'attn_norm')), L)
        y = self.rms(res, self.w(L, 'ffn_norm'))
        routed = self.rms(x, self.w(L, 'ffn_pre_exp_norm')) if self.has(L, 'ffn_pre_exp_norm') else y
        y = self.rms(res + self.moe(y, routed, L), self.w(L, 'nextn.shared_head_norm'))
        return y[-1] @ self.t['output.weight'].T


# ── images: a Pixtral tower ─────────────────────────────────────────────
IMG, IMG_BREAK, IMG_END = (SPECIAL.index(x) for x in ('[IMG]', '[IMG_BREAK]', '[IMG_END]'))
VIS = dict(ne=256, nff=512, nh=2, nl=3, ps=14, side=140, mean=[0.48, 0.45, 0.4], std=[0.27, 0.26, 0.28], eps=1e-5, base=10000.0)


def make_mmproj(path):
    v, rng, w = VIS, np.random.default_rng(1571), Writer()
    n, nf, proj = v['ne'], v['nff'], CFG['n_embd']
    w.str('general.architecture', 'clip')
    w.str('clip.projector_type', 'pixtral')
    w.bool('clip.has_vision_encoder', True)
    w.bool('clip.use_silu', True)
    for k, x in (('projection_dim', proj), ('image_size', v['side']), ('preproc_image_size', v['side']), ('patch_size', v['ps']),
                 ('embedding_length', n), ('feed_forward_length', nf), ('block_count', v['nl']), ('attention.head_count', v['nh']),
                 ('spatial_merge_size', 2)):
        w.u32('clip.vision.' + k, x)
    w.f32('clip.vision.attention.layer_norm_epsilon', v['eps'])
    w.f32('clip.rope.freq_base', v['base'])
    w.f32s('clip.vision.image_mean', v['mean'])
    w.f32s('clip.vision.image_std', v['std'])
    w.str('clip.vision.image_resize_algo', 'bicubic_opencv')

    def mat(name, rows, cols, ty=30):
        w.tensor(name + '.weight', rng.normal(0, 1 / np.sqrt(cols), (rows, cols)), ty)

    def gain(name):
        w.tensor(name + '.weight', rng.normal(1, 0.1, n), 0)
    w.tensor('v.patch_embd.weight', rng.normal(0, 0.04, (n, 3, v['ps'], v['ps'])), 0)
    gain('v.pre_ln')
    for L in range(v['nl']):
        b = 'v.blk.%d.' % L
        gain(b + 'ln1')
        gain(b + 'ln2')
        for x in ('attn_q', 'attn_k', 'attn_v', 'attn_out'):
            mat(b + x, n, n)
        mat(b + 'ffn_gate', nf, n)
        mat(b + 'ffn_up', nf, n)
        mat(b + 'ffn_down', n, nf)
    gain('mm.input_norm')
    mat('mm.patch_merger', n, 4 * n, 0)
    mat('mm.1', proj, n)
    mat('mm.2', proj, proj)
    w.tensor('v.token_embd.img_break', np.zeros(proj), 0)
    w.save(path)


def picture(w, h, mode):
    y, x = np.mgrid[0:h, 0:w]
    ch = [x * 255 // max(w - 1, 1), y * 255 // max(h - 1, 1), ((x ^ y) * 7) & 255]
    if mode == 'rgba':
        ch.append((x * 3 + y * 5) & 255)
    return np.stack(ch, axis=-1).astype(np.uint8)


def save_png(a, path):
    import zlib

    def part(tag, b):
        return struct.pack('>I', len(b)) + tag + b + struct.pack('>I', zlib.crc32(tag + b))
    h, w, c = a.shape
    rows = b''.join(b'\0' + a[y].tobytes() for y in range(h))
    with open(path, 'wb') as f:
        f.write(b'\x89PNG\r\n\x1a\n' + part(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 6 if c == 4 else 2, 0, 0, 0))
                + part(b'IDAT', zlib.compress(rows)) + part(b'IEND', b''))


def cubic(a, m):
    """axis 0 of a resized to m as OpenCV's INTER_CUBIC does"""
    n = a.shape[0]
    pos = (np.arange(m) + 0.5) * n / m - 0.5
    at = np.floor(pos)
    x = pos - at
    A = -0.75

    def near(t): return ((A + 2) * t - (A + 3)) * t * t + 1
    w = [A * x * (1 - x) ** 2, near(x), near(1 - x)]
    w.append(1 - sum(w))
    return sum(k.reshape((-1,) + (1,) * (a.ndim - 1)) * a[np.clip(at + i - 1, 0, n - 1).astype(int)] for i, k in enumerate(w))


def see(path, img, most):
    """the grid of an image's tokens, [across, down], and their rows"""
    v = VIS
    data, doff, infos = kquant_ref.read_gguf(path)
    t = {}
    for nm, dims, ty, rel in infos:
        cnt = int(np.prod(dims))
        raw = bytes(data[doff + rel:doff + rel + cnt * (2 if ty == 30 else 4)])
        a = (np.frombuffer(raw, '<u2').astype('<u4') << 16).view('<f4') if ty == 30 else np.frombuffer(raw, '<f4')
        t[nm] = a.astype(np.float64).reshape(dims[::-1])

    def rms(x, name):
        return x / np.sqrt((x * x).mean(-1, keepdims=True) + v['eps']) * t[name + '.weight']

    a = img.astype(np.int64)
    if a.shape[2] == 4:
        k = a[..., :3] * a[..., 3:] + 255 * (255 - a[..., 3:]) + 128
        a = (k + (k >> 8)) >> 8
    h, w = a.shape[:2]
    ps, ratio = v['ps'], max(1.0, max(w, h) / v['side'])
    while True:
        nx, ny = ((max(1, round(z / ratio)) - 1) // (2 * ps) + 1 for z in (w, h))
        if nx * ny <= most:
            break
        ratio *= max(1.005, (nx * ny / most) ** 0.5)
    W, H = 2 * nx, 2 * ny
    px = cubic(cubic(a.astype(np.float64), H * ps).swapaxes(0, 1), W * ps).swapaxes(0, 1)
    px = (px / 255 - np.array(v['mean'])) / np.array(v['std'])
    pt = px.reshape(H, ps, W, ps, 3).transpose(0, 2, 4, 1, 3).reshape(H * W, -1)
    n, nh, hd = v['ne'], v['nh'], v['ne'] // v['nh']
    x = rms(pt @ t['v.patch_embd.weight'].reshape(n, -1).T, 'v.pre_ln')
    # neighbouring dims as complex numbers: the first half of a head turns
    # with the row by every other frequency, the second with the column by
    # those between
    fr = v['base'] ** (-np.arange(0, hd, 2) / hd)
    row, col = np.repeat(np.arange(H), W), np.tile(np.arange(W), H)
    turn = np.exp(1j * np.concatenate([np.outer(row, fr[0::2]), np.outer(col, fr[1::2])], axis=1))[:, None, :]

    def rope(q):
        z = (q[..., 0::2] + 1j * q[..., 1::2]) * turn
        return np.stack([z.real, z.imag], axis=-1).reshape(q.shape)
    for L in range(v['nl']):
        b = 'v.blk.%d.' % L
        y = rms(x, b + 'ln1')
        q, k, u = ((y @ t[b + z + '.weight'].T).reshape(-1, nh, hd) for z in ('attn_q', 'attn_k', 'attn_v'))
        s = np.einsum('ihd,jhd->hij', rope(q), rope(k)) / np.sqrt(hd)
        s = np.exp(s - s.max(-1, keepdims=True))
        s /= s.sum(-1, keepdims=True)
        x = x + np.einsum('hij,jhd->ihd', s, u).reshape(-1, n) @ t[b + 'attn_out.weight'].T
        y = rms(x, b + 'ln2')
        g = y @ t[b + 'ffn_gate.weight'].T
        x = x + (g / (1 + np.exp(-g)) * (y @ t[b + 'ffn_up.weight'].T)) @ t[b + 'ffn_down.weight'].T
    x = rms(x, 'mm.input_norm').reshape(ny, 2, nx, 2, n).transpose(0, 2, 4, 1, 3).reshape(nx * ny, 4 * n)
    x = x @ t['mm.patch_merger.weight'].T @ t['mm.1.weight'].T
    from math import erf
    x = x * 0.5 * (1 + np.vectorize(erf)(x / np.sqrt(2)))
    return [nx, ny], x @ t['mm.2.weight'].T


def main():
    cmd = sys.argv[1]
    if cmd == 'make':
        for kv in sys.argv[5:]:
            CFG[kv.split('=')[0]] = int(kv.split('=')[1])
        make(sys.argv[2], sys.argv[3], (sys.argv[4] if len(sys.argv) > 4 else '') or None)
    elif cmd == 'logits':
        for v in Model(sys.argv[2]).logits([int(x) for x in sys.argv[3].split()]):
            print(repr(float(v)))
    elif cmd == 'greedy':
        m, ids, out = Model(sys.argv[2]), [int(x) for x in sys.argv[3].split()], []
        for _ in range(int(sys.argv[4])):
            out.append(int(m.logits(ids + out).argmax()))
        print(' '.join(map(str, out)))
    elif cmd == 'mmproj':
        make_mmproj(sys.argv[2])
    elif cmd == 'picture':
        save_png(picture(int(sys.argv[2]), int(sys.argv[3]), sys.argv[4]), sys.argv[5])
    elif cmd == 'vision':
        grid, rows = see(sys.argv[2], picture(int(sys.argv[3]), int(sys.argv[4]), sys.argv[5]), int(sys.argv[6]))
        print(*grid)
        for x in rows.reshape(-1):
            print(repr(float(x)))
    elif cmd == 'see':
        (nx, ny), rows = see(sys.argv[3], picture(int(sys.argv[4]), int(sys.argv[5]), sys.argv[6]), 1 << 30)
        ids = []
        for i in (int(x) for x in sys.argv[7].split()):
            if i == IMG and IMG not in ids:
                for y in range(ny):
                    ids += [IMG] * nx + [IMG_END if y == ny - 1 else IMG_BREAK]
            else:
                ids.append(i)
        m, out = Model(sys.argv[2]), []
        for _ in range(int(sys.argv[8])):
            out.append(int(m.logits(ids + out, rows).argmax()))
        print(' '.join(map(str, out)))
    elif cmd == 'see2':
        two = [see(sys.argv[3], picture(100, 60, 'rgb'), 1 << 30), see(sys.argv[3], picture(300, 200, 'rgba'), 1 << 30)]
        ids, k = [], 0
        for i in (int(x) for x in sys.argv[4].split()):
            if i == IMG:
                (nx, ny), k = two[k][0], k + 1
                for y in range(ny):
                    ids += [IMG] * nx + [IMG_END if y == ny - 1 else IMG_BREAK]
            else:
                ids.append(i)
        m, out = Model(sys.argv[2]), []
        for _ in range(int(sys.argv[5])):
            out.append(int(m.logits(ids + out, np.concatenate([r for _, r in two])).argmax()))
        print(' '.join(map(str, out)))
    elif cmd == 'mtplogits':
        ids = [int(x) for x in sys.argv[4].split()]
        h = Model(sys.argv[2]).hidden(ids[:-1])
        for v in Model(sys.argv[3]).mtp_logits(h, ids[1:]):
            print(repr(float(v)))
    elif cmd == 'chat':
        import json
        chat = json.load(open(sys.argv[2], encoding='utf-8'))[int(sys.argv[3])]
        want = chat.pop('want')
        json.dump(chat, open(sys.argv[4], 'w', encoding='utf-8'), ensure_ascii=False)
        if len(sys.argv) > 5:
            from jinja2.sandbox import ImmutableSandboxedEnvironment
            env = ImmutableSandboxedEnvironment(trim_blocks=True, lstrip_blocks=True)
            env.filters['tojson'] = lambda x: json.dumps(x, ensure_ascii=False)

            def refuse(m):
                raise ValueError(m)
            env.globals['raise_exception'] = refuse
            t = env.from_string(open(sys.argv[5], encoding='utf-8').read())
            # (the tokenizer adds BOS)
            if t.render(bos_token='', eos_token='</s>', add_generation_prompt=True, **chat) != want:
                sys.exit("the template renders conversation %s otherwise than its `want`" % sys.argv[3])
        sys.stdout.buffer.write(want.encode())
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
