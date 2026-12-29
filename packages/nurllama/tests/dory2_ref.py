# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The dory2 architecture (NVIDIA's Nemotron Labs Dory 2.0) in numpy, on a
tiny random model this script writes itself.

    make OUT.gguf TYPE [KEY=N …]    a model with random weights; TYPE f32 or
                                    bf16 (its matrices, as the published file);
                                    KEY=N changes the shape (CFG below)
    hf MODEL.gguf OUTDIR            … as the checkpoint directory it would be: its
                                    matrices bf16, the rest as the GGUF has it
    logits MODEL "id id …" [K [M]]  the last position's logits, one a line:
                                    K loops (the file's own without), KV rows
                                    M: per_loop or last_loop (the file's own)
    greedy MODEL "id id …" N [K]    N greedy ids

    chat CHATS K OUT.json [TEMPLATE]
                                    conversation K of CHATS as the model's
                                    template renders it (its `want`; checked
                                    against TEMPLATE, the Jinja, when given);
                                    the request into OUT
    wants CHATS TEMPLATE            CHATS with every `want` rendered anew

The forward pass is written from the model's description and its two published
implementations (llama.cpp's and vLLM's pull requests), in float64, one
position at a time through the recurrent mixer. It shares no code with
nurllama but the GGUF block decoders nemochonk_ref.py uses.
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nemochonk_ref as nc  # noqa: E402
from nemochonk_ref import kquant_ref  # noqa: E402

# M the recurrent mixer, * attention, - the FFN, one a layer: `n_in` layers,
# `n_rec` that run `loops` times, and the rest
CFG = dict(n_embd=256, pattern='M-*' + 'M-*M-' + 'M*-', n_in=3, n_rec=5, loops=4, max_loops=4, cond=32, rank=16, mix=1,
           n_head=6, n_kv=2, head_dim=128, n_ff=512, hk=2, hv=8, dk=64, dv=32, r=3, kconv=4, ctx=8192, eps=1e-5, last=0)


def make(path, kind):
    c, w, rng = CFG, nc.Writer(), np.random.default_rng(2029)
    ty = 0 if kind == 'f32' else 30
    A, n, nl = 'dory2.', c['n_embd'], len(c['pattern'])
    inner = c['hv'] * c['dv']
    w.str('general.architecture', 'dory2')
    w.str('general.name', 'tiny dory2')
    for k, v in (('block_count', nl), ('context_length', c['ctx']), ('embedding_length', n), ('feed_forward_length', c['n_ff']),
                 ('attention.head_count', c['n_head']), ('attention.head_count_kv', c['n_kv']),
                 ('attention.key_length', c['head_dim']), ('attention.value_length', c['head_dim']),
                 ('input_layer_count', c['n_in']), ('recurrent_layer_count', c['n_rec']),
                 ('output_layer_count', nl - c['n_in'] - c['n_rec']), ('num_loops', c['loops']),
                 ('loop_conditioning.hidden_size', c['cond']), ('loop_conditioning.max_loops', c['max_loops']),
                 ('loop_adapter_rank', c['rank']), ('ssm.conv_kernel', c['kconv']), ('ssm.inner_size', inner),
                 ('ssm.state_size', c['dk']), ('ssm.time_step_rank', c['hv']), ('ssm.group_count', c['hk']),
                 ('ssm.householder_count', c['r'])):
        w.u32(A + k, v)
    w.f32(A + 'attention.layer_norm_rms_epsilon', c['eps'])
    w.str(A + 'layer_pattern', c['pattern'])
    w.str(A + 'recurrent_kv_cache_mode', 'last_loop' if c['last'] else 'per_loop')
    w.bool(A + 'loop_input_mixing', bool(c['mix']))
    toks = nc.SPECIAL + nc.byte_enc() + [m.replace(' ', '') for m in nc.MERGES]
    w.str('tokenizer.ggml.model', 'gpt2')
    w.str('tokenizer.ggml.pre', 'tekken-num3')
    w.strs('tokenizer.ggml.tokens', toks)
    w.i32s('tokenizer.ggml.token_type', [3] * len(nc.SPECIAL) + [1] * (len(toks) - len(nc.SPECIAL)))
    w.strs('tokenizer.ggml.merges', nc.MERGES)
    w.u32('tokenizer.ggml.bos_token_id', 1)
    w.u32('tokenizer.ggml.eos_token_id', 2)
    w.bool('tokenizer.ggml.add_bos_token', True)

    def lin(name, rows, cols, g=1.0, bias=None):
        w.tensor(name + '.weight', rng.normal(0, g / np.sqrt(cols), (rows, cols)), ty)
        if bias is not None:
            w.tensor(name + '.bias', rng.normal(0, bias, rows), 0)

    def gain(name, k, m=1.0, s=0.1):
        w.tensor(name, rng.normal(m, s, k), 0)
    lin('token_embd', len(toks), n, np.sqrt(n))
    lin('output', len(toks), n)
    gain('output_norm.weight', n)
    d = c['cond']
    lin('loop_cond_up', d, 2 * d, 1.0, 0.1)
    lin('loop_cond_down', d, d, 1.0, 0.1)
    for x in ('gamma', 'beta') + (('mix',) if c['mix'] else ()):
        lin('loop_input_mix' if x == 'mix' else 'loop_entry_' + x, n, d, 0.3, 0.1)
    lin('loop_exit_gate', n, d, 0.3, 0.3)
    gain('loop_entry_norm.weight', n)
    lin('state_update', n, n, 1.0, 0.3)
    gain('state_alpha.weight', n, 0.5, 0.3)
    kd, r = c['hk'] * c['dk'], c['r']
    for L, k in enumerate(c['pattern']):
        B = 'blk.%d.' % L
        gain(B + 'attn_norm.weight', n)
        if L >= c['n_in']:
            for x in ('gamma', 'beta', 'gate'):
                lin(B + 'loop_' + x, n, d, 0.3, 0.1)
            if c['rank']:
                lin(B + 'loop_adapter_gate', c['rank'], d, 1.0, 0.5)
                lin(B + 'loop_adapter_up', n, c['rank'])
                lin(B + 'loop_adapter_down', c['rank'], n)
        if k == '-':
            lin(B + 'ffn_up', c['n_ff'], n)
            lin(B + 'ffn_down', n, c['n_ff'])
        elif k == '*':
            lin(B + 'attn_q', c['n_head'] * c['head_dim'], n, 3.0)
            lin(B + 'attn_k', c['n_kv'] * c['head_dim'], n, 3.0)
            lin(B + 'attn_v', c['n_kv'] * c['head_dim'], n)
            lin(B + 'attn_output', n, c['n_head'] * c['head_dim'])
        else:
            lin(B + 'attn_q', kd, n)
            lin(B + 'attn_k', r * kd, n)
            lin(B + 'attn_v', r * inner, n)
            lin(B + 'attn_gate', inner, n)
            lin(B + 'ssm_alpha', c['hv'], n)
            lin(B + 'ssm_beta', r * c['hv'], n)
            lin(B + 'ssm_out', n, inner)
            gain(B + 'ssm_dt.bias', c['hv'], 0.0, 1.0)
            w.tensor(B + 'ssm_a', -np.exp(rng.normal(-2.5, 1, c['hv'])), 0)
            w.tensor(B + 'ssm_conv1d.weight', rng.normal(0, 0.5, (r * inner + (r + 1) * kd, c['kconv'])), 0)
            gain(B + 'ssm_norm.weight', inner)
    w.save(path)


HF = dict(x.split('=') for x in '''token_embd=embed_tokens output_norm=norm_f loop_cond_up=loop_conditioner.mlp.0
loop_cond_down=loop_conditioner.mlp.2 loop_entry_norm=loop_seam.entry_norm loop_entry_gamma=loop_seam.entry_gamma
loop_entry_beta=loop_seam.entry_beta loop_exit_gate=loop_seam.exit_gate loop_input_mix=loop_seam.input_mix
state_update=state_update.proj state_alpha.weight=state_update.base_alpha_raw attn_norm=norm attn_q=mixer.q_proj
attn_k=mixer.k_proj attn_v=mixer.v_proj attn_gate=mixer.z_proj attn_output=mixer.o_proj ffn_up=mixer.up_proj
ffn_down=mixer.down_proj ssm_out=mixer.out_proj ssm_alpha=mixer.a_proj ssm_beta=mixer.b_proj ssm_conv1d=mixer.conv1d
ssm_norm=mixer.norm ssm_dt.bias=mixer.dt_bias ssm_a=mixer.A_log loop_gamma=loop_conditioning.gamma_head
loop_beta=loop_conditioning.beta_head loop_gate=loop_conditioning.gate_head loop_adapter_gate=loop_conditioning.adapter_gate
loop_adapter_up=loop_conditioning.up_proj loop_adapter_down=loop_conditioning.down_proj'''.split())


def hf(path, out):
    m = Model(path)
    kv, head, data = m.kv, {}, b''
    for name, a in m.t.items():
        at, rest = 'model.', name
        if name.startswith('blk.'):
            _, n, rest = name.split('.', 2)
            at += 'layers.%s.' % n
        base, _, end = rest.rpartition('.')
        hn = 'lm_head.weight' if name == 'output.weight' else at + (HF[rest] if rest in HF else HF[base] + '.' + end)
        if rest == 'ssm_a':
            a = np.log(-a)
        if rest == 'ssm_conv1d.weight':
            a = a[:, None, :]
        bf = a.ndim == 2
        raw = nc.bf16(a) if bf else a.astype('<f4').tobytes()
        head[hn] = dict(dtype='BF16' if bf else 'F32', shape=list(a.shape), data_offsets=[len(data), len(data) + len(raw)])
        data += raw
    h = json.dumps(head).encode()
    h += b' ' * (-len(h) % 8)
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, 'model.safetensors'), 'wb') as f:
        f.write(len(h).to_bytes(8, 'little') + h + data)
    kinds = {'M': 'linear_attention', '*': 'full_attention', '-': 'mlp'}
    cfg = dict(model_type='dory2', vocab_size=m.t['output.weight'].shape[0], hidden_size=kv['embedding_length'],
               rms_norm_eps=kv['attention.layer_norm_rms_epsilon'], max_position_embeddings=kv['context_length'],
               num_hidden_layers=kv['block_count'], num_attention_heads=kv['attention.head_count'],
               num_key_value_heads=kv['attention.head_count_kv'], head_dim=kv['attention.key_length'],
               intermediate_size=kv['feed_forward_length'], hidden_act='relu2', linear_num_value_heads=kv['ssm.time_step_rank'],
               linear_value_head_dim=kv['ssm.inner_size'] // kv['ssm.time_step_rank'], linear_num_key_heads=kv['ssm.group_count'],
               linear_key_head_dim=kv['ssm.state_size'], linear_conv_kernel_dim=kv['ssm.conv_kernel'],
               linear_num_householder=kv['ssm.householder_count'], n_input_layers=kv['input_layer_count'],
               n_recurrent_layers=kv['recurrent_layer_count'], n_output_layers=kv['output_layer_count'],
               n_recurrent_loops=kv['num_loops'], loop_conditioning_hidden_size=kv['loop_conditioning.hidden_size'],
               loop_conditioning_max_loops=kv['loop_conditioning.max_loops'], loop_adapter_rank=kv['loop_adapter_rank'],
               loop_input_mixing=kv['loop_input_mixing'], recurrent_kv_cache_mode=kv['recurrent_kv_cache_mode'],
               layer_types=[kinds[x] for x in kv['layer_pattern']], bos_token_id=1, eos_token_id=2)
    toks = kv['tokenizer.ggml.tokens']
    ns = len(nc.SPECIAL)
    rx = ('[^\\r\\n\\p{L}\\p{N}]?[\\p{Lu}\\p{Lt}\\p{Lm}\\p{Lo}\\p{M}]*[\\p{Ll}\\p{Lm}\\p{Lo}\\p{M}]+|[^\\r\\n\\p{L}\\p{N}]?[\\p{Lu}\\p{Lt}\\p{Lm}'
          '\\p{Lo}\\p{M}]+[\\p{Ll}\\p{Lm}\\p{Lo}\\p{M}]*|\\p{N}| ?[^\\s\\p{L}\\p{N}]+[\\r\\n/]*|\\s*[\\r\\n]+|\\s+(?!\\S)|\\s+')
    tok = dict(added_tokens=[dict(id=i, content=t, special=True) for i, t in enumerate(toks[:ns])],
               pre_tokenizer=dict(type='Sequence', pretokenizers=[dict(type='Split', pattern=dict(Regex=rx)), dict(type='ByteLevel')]),
               model=dict(type='BPE', vocab={t: i for i, t in enumerate(toks)}, merges=kv['tokenizer.ggml.merges']))
    for n, x in (('config', cfg), ('tokenizer', tok), ('tokenizer_config', dict(add_bos_token=False))):
        with open(os.path.join(out, n + '.json'), 'w') as f:
            json.dump(x, f)


def render(c, template):
    """transformers' way of rendering a chat template."""
    import jinja2
    from jinja2.sandbox import ImmutableSandboxedEnvironment
    env = ImmutableSandboxedEnvironment(trim_blocks=True, lstrip_blocks=True, extensions=['jinja2.ext.loopcontrols'])
    env.filters['tojson'] = lambda x, **k: json.dumps(x, ensure_ascii=False)
    msgs = json.loads(json.dumps(c['messages']))
    for m in msgs:
        for t in m.get('tool_calls') or []:
            t['function']['arguments'] = json.loads(t['function']['arguments'])
    kw = dict(c.get('chat_template_kwargs', {}))
    if c.get('reasoning_effort') == 'medium':
        kw['medium_effort'] = True
    if c.get('tools'):
        kw['tools'] = c['tools']
    return env.from_string(open(template, encoding='utf-8').read()).render(messages=msgs, add_generation_prompt=True, **kw)


def sig(x): return 1 / (1 + np.exp(-x))
def silu(x): return x * sig(x)


class Model:
    def __init__(self, path, loops=0, mode=''):
        kv = {k[6:] if k.startswith('dory2.') else k: v for k, v in nc.read_kv(path).items()}
        data, doff, infos = kquant_ref.read_gguf(path)
        self.kv, self.t = kv, {}
        for nm, dims, ty, rel in infos:
            cnt = int(np.prod(dims))
            if ty in (0, 30):
                raw = bytes(data[doff + rel:doff + rel + (4 if ty == 0 else 2) * cnt])
                a = np.frombuffer(raw, '<f4') if ty == 0 else (np.frombuffer(raw, '<u2').astype('<u4') << 16).view('<f4')
            else:
                nb = cnt // kquant_ref.BLK[ty] * kquant_ref.BSZ[ty]
                a = kquant_ref.DEQ[ty](bytes(data[doff + rel:doff + rel + nb]), cnt)
            self.t[nm] = a.astype(np.float64).reshape(dims[::-1])
        self.loops = loops or kv['num_loops']
        self.last = (mode or kv['recurrent_kv_cache_mode']) == 'last_loop'
        self.eps = kv['attention.layer_norm_rms_epsilon']
        self.reset()

    def reset(self):
        self.kvs, self.conv, self.S = {}, {}, {}

    def lin(self, name, x):
        y = x @ self.t[name + '.weight'].T
        return y + self.t[name + '.bias'] if name + '.bias' in self.t else y

    def rms(self, x, g):
        return x / np.sqrt((x * x).mean(-1, keepdims=True) + self.eps) * self.t[g]

    def condition(self, k):
        half = self.kv['loop_conditioning.hidden_size'] // 2
        top = self.kv['loop_conditioning.max_loops']
        fr = np.exp(-np.log(100.0) * np.arange(half) / half)
        a = [100.0 * v * fr for v in ((k + 1) / self.loops, min(self.loops, top) / top)]
        return self.lin('loop_cond_down', silu(self.lin('loop_cond_up', np.concatenate([f(x) for x in a for f in (np.cos, np.sin)]))))

    def gdp(self, x, B, slot):
        kv, T = self.kv, x.shape[0]
        hk, hv, dk, r = kv['ssm.group_count'], kv['ssm.time_step_rank'], kv['ssm.state_size'], kv['ssm.householder_count']
        inner, K = kv['ssm.inner_size'], kv['ssm.conv_kernel']
        dv, kd = inner // hv, hk * dk
        cat = np.concatenate([self.lin(B + 'attn_' + n, x) for n in 'vkq'], axis=1)
        pad = np.concatenate([self.conv.get(slot, np.zeros((K - 1, cat.shape[1]))), cat])
        self.conv[slot] = pad[-(K - 1):]
        cw = self.t[B + 'ssm_conv1d.weight']
        y = silu(sum(pad[j:j + T] * cw[:, j] for j in range(K)))
        v = y[:, :r * inner].reshape(T, r, hv, dv)
        k = y[:, r * inner:r * (inner + kd)].reshape(T, r, hk, dk)
        q = y[:, r * (inner + kd):].reshape(T, hk, dk)
        k = np.repeat(k / np.sqrt((k * k).sum(-1, keepdims=True) + 1e-6), hv // hk, axis=2)
        q = np.repeat(q / np.sqrt((q * q).sum(-1, keepdims=True) + 1e-6) / np.sqrt(dk), hv // hk, axis=1)
        beta = sig(self.lin(B + 'ssm_beta', x)).reshape(T, r, hv)
        g = np.exp(np.logaddexp(0, self.lin(B + 'ssm_alpha', x) + self.t[B + 'ssm_dt.bias']) * self.t[B + 'ssm_a'])
        S = self.S.get(slot, np.zeros((hv, dk, dv)))
        o = np.zeros((T, hv, dv))
        for t in range(T):
            S = S * g[t][:, None, None]
            for u in range(r):
                d = (v[t, u] - np.einsum('hij,hi->hj', S, k[t, u])) * beta[t, u][:, None]
                S = S + k[t, u][:, :, None] * d[:, None, :]
            o[t] = np.einsum('hij,hi->hj', S, q[t])
        self.S[slot] = S
        o = (o.reshape(T, inner) * silu(self.lin(B + 'attn_gate', x))).reshape(T, hk, -1)
        o = (o / np.sqrt((o * o).mean(-1, keepdims=True) + self.eps)).reshape(T, inner)
        return self.lin(B + 'ssm_out', o * self.t[B + 'ssm_norm.weight'])

    def attn(self, x, B, read, write):
        kv, T = self.kv, x.shape[0]
        nh, nk, hd = kv['attention.head_count'], kv['attention.head_count_kv'], kv['attention.key_length']
        q = self.lin(B + 'attn_q', x).reshape(T, nh, hd)
        k, v = (self.lin(B + 'attn_' + n, x).reshape(T, nk, hd) for n in 'kv')
        if read in self.kvs:
            k, v = (np.concatenate([p, a]) for p, a in zip(self.kvs[read], (k, v)))
        if write:
            self.kvs[read] = (k, v)
        P = k.shape[0] - T
        k, v = np.repeat(k, nh // nk, axis=1), np.repeat(v, nh // nk, axis=1)
        s = np.einsum('thd,uhd->htu', q, k) / np.sqrt(hd)
        s = np.where(np.arange(P + T)[None, :] <= P + np.arange(T)[:, None], s, -np.inf)
        s = np.exp(s - s.max(-1, keepdims=True))
        s /= s.sum(-1, keepdims=True)
        return self.lin(B + 'attn_output', np.einsum('htu,uhd->thd', s, v).reshape(T, nh * hd))

    def layer(self, x, L, c, k):
        B, kind = 'blk.%d.' % L, self.kv['layer_pattern'][L]
        y, gate = self.rms(x, B + 'attn_norm.weight'), 1.0
        if c is not None:
            y = y * (1 + self.lin(B + 'loop_gamma', c)) + self.lin(B + 'loop_beta', c)
            gate = 1 + self.lin(B + 'loop_gate', c)
            if B + 'loop_adapter_up.weight' in self.t:
                y = y + self.lin(B + 'loop_adapter_up', self.lin(B + 'loop_adapter_down', y) * self.lin(B + 'loop_adapter_gate', c))
        if kind == '-':
            y = self.lin(B + 'ffn_down', np.maximum(self.lin(B + 'ffn_up', y), 0) ** 2)
        elif kind == 'M':
            y = self.gdp(y, B, (L, k))
        else:
            y = self.attn(y, B, (L, 0 if self.last else k), not self.last or k in (-1, self.loops - 1))
        return x + y * gate

    def chunk(self, ids):
        a, b = self.kv['input_layer_count'], self.kv['input_layer_count'] + self.kv['recurrent_layer_count']
        x = self.t['token_embd.weight'][ids]
        for L in range(a):
            x = self.layer(x, L, None, -1)
        first = state = x
        for k in range(self.loops):
            c = self.condition(k)
            inp = x = state + first
            if k:
                x = self.rms(x, 'loop_entry_norm.weight') * (1 + self.lin('loop_entry_gamma', c)) + self.lin('loop_entry_beta', c)
                if self.kv['loop_input_mixing']:
                    x = x + first * self.lin('loop_input_mix', c)
            for L in range(a, b):
                x = self.layer(x, L, c, k)
            beta = sig(self.lin('state_update', inp)) * np.logaddexp(0, self.t['state_alpha.weight'])
            state = state + beta * (x - state) * (self.lin('loop_exit_gate', c) + (k == 0))
        x = state
        for L in range(b, self.kv['block_count']):
            x = self.layer(x, L, c, -1)
        return self.rms(x, 'output_norm.weight') @ self.t['output.weight'].T

    def logits(self, ids, step=512):
        # (what a loop reads of its own chunk depends on the chunk where only
        # the last loop's rows are kept)
        for i in range(0, len(ids), step):
            y = self.chunk(ids[i:i + step])
        return y[-1]


if __name__ == '__main__':
    cmd, a = sys.argv[1], sys.argv[2:]
    if cmd == 'make':
        for x in a[2:]:
            k, v = x.split('=')
            CFG[k] = type(CFG[k])(v)
        make(a[0], a[1])
        sys.exit(0)
    if cmd == 'chat':
        with open(a[0], encoding='utf-8') as f:
            c = json.load(f)[int(a[1])]
        want = c.pop('want')
        if len(a) > 3 and render(c, a[3]) != want:
            sys.exit('the template itself renders something else')
        with open(a[2], 'w', encoding='utf-8') as f:
            json.dump(c, f, ensure_ascii=False)
        sys.stdout.write(want)
        sys.exit(0)
    if cmd == 'wants':
        with open(a[0], encoding='utf-8') as f:
            cs = json.load(f)
        for c in cs:
            c['want'] = render(c, a[1])
        with open(a[0], 'w', encoding='utf-8') as f:
            f.write('[\n' + ',\n'.join(' ' + json.dumps(c, ensure_ascii=False) for c in cs) + '\n]\n')
        sys.exit(0)
    if cmd == 'hf':
        hf(a[0], a[1])
        sys.exit(0)
    ids = [int(x) for x in a[1].split()]
    if cmd == 'logits':
        for v in Model(a[0], int(a[2]) if len(a) > 2 else 0, a[3] if len(a) > 3 else '').logits(ids):
            print('%.9g' % v)
    elif cmd == 'greedy':
        m, out = Model(a[0], int(a[3]) if len(a) > 3 else 0), []
        y = m.logits(ids)
        for _ in range(int(a[2])):
            out.append(int(y.argmax()))
            y = m.logits(out[-1:])
        print(*out)
    else:
        sys.exit('dory2_ref.py: no command ' + cmd)
