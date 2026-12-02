import struct
# Vectorised ggml dequantisation (numpy) — same layouts as the scalar
# reference in packages/gguf/tests/kquant_ref.py, fast enough to run a
# whole 0.5B forward pass.
import numpy as np

def _f16(b):  # (n,2) uint8 → float32
    return b.view(np.uint8).reshape(-1, 2).copy().view('<f2').astype(np.float32).ravel()

def deq_q8_0(raw, n):
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 34)
    d = _f16(b[:, 0:2])[:, None]
    q = b[:, 2:34].view(np.int8).astype(np.float32)
    return (d * q).ravel()[:n]

def deq_q5_0(raw, n):
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 22)
    d = _f16(b[:, 0:2])[:, None]
    qh = b[:, 2:6].copy().view('<u4').ravel()[:, None]
    qs = b[:, 6:22]
    j = np.arange(16)
    lo = (qs & 0xF) | (((qh >> j) & 1) << 4).astype(np.uint8)
    hi = (qs >> 4) | (((qh >> (j + 16)) & 1) << 4).astype(np.uint8)
    out = np.empty((b.shape[0], 32), dtype=np.float32)
    out[:, :16] = d * (lo.astype(np.float32) - 16)
    out[:, 16:] = d * (hi.astype(np.float32) - 16)
    return out.ravel()[:n]

def _k4_scales(sc):           # sc: (nb,12) uint8 → (nb,8) scale, (nb,8) min
    s = np.empty((sc.shape[0], 8), dtype=np.float32)
    m = np.empty((sc.shape[0], 8), dtype=np.float32)
    for j in range(8):
        if j < 4:
            s[:, j] = sc[:, j] & 63
            m[:, j] = sc[:, j + 4] & 63
        else:
            s[:, j] = (sc[:, j + 4] & 0xF) | ((sc[:, j - 4] >> 6) << 4)
            m[:, j] = (sc[:, j + 4] >> 4) | ((sc[:, j] >> 6) << 4)
    return s, m

def deq_q4_k(raw, n):
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 144)
    d = _f16(b[:, 0:2])[:, None]
    dmin = _f16(b[:, 2:4])[:, None]
    s, m = _k4_scales(b[:, 4:16])
    qs = b[:, 16:144].reshape(-1, 4, 32)          # 4 groups of 32 bytes
    lo = (qs & 0xF).astype(np.float32)            # sub-blocks 0,2,4,6
    hi = (qs >> 4).astype(np.float32)             # sub-blocks 1,3,5,7
    out = np.empty((b.shape[0], 8, 32), dtype=np.float32)
    for sub in range(8):
        q = lo[:, sub // 2] if sub % 2 == 0 else hi[:, sub // 2]
        out[:, sub] = (d * s[:, sub:sub+1]) * q - (dmin * m[:, sub:sub+1])
    return out.reshape(b.shape[0], 256).ravel()[:n]

def deq_q5_k(raw, n):
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 176)
    d = _f16(b[:, 0:2])[:, None]
    dmin = _f16(b[:, 2:4])[:, None]
    s, m = _k4_scales(b[:, 4:16])
    qh = b[:, 16:48]
    qs = b[:, 48:176].reshape(-1, 4, 32)
    out = np.empty((b.shape[0], 8, 32), dtype=np.float32)
    for sub in range(8):
        base = qs[:, sub // 2]
        q = (base & 0xF) if sub % 2 == 0 else (base >> 4)
        hbit = ((qh >> sub) & 1).astype(np.float32)
        out[:, sub] = (d * s[:, sub:sub+1]) * (q.astype(np.float32) + hbit * 16) - (dmin * m[:, sub:sub+1])
    return out.reshape(b.shape[0], 256).ravel()[:n]

def deq_q6_k(raw, n):
    b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 210)
    ql = b[:, 0:128]; qh = b[:, 128:192]
    sc = b[:, 192:208].view(np.int8).astype(np.float32)
    d = _f16(b[:, 208:210])[:, None]
    out = np.empty((b.shape[0], 256), dtype=np.float32)
    l = np.arange(32)
    iss = l // 16
    for nn in range(2):
        ql0 = ql[:, nn*64:(nn+1)*64]; qh0 = qh[:, nn*32:(nn+1)*32]
        sc0 = sc[:, nn*8:(nn+1)*8]
        b1 = ql0[:, 0:32].astype(np.int16); b2 = ql0[:, 32:64].astype(np.int16)
        h = qh0.astype(np.int16)
        q1 = ((b1 & 0xF) | ((h & 3) << 4)) - 32
        q2 = ((b2 & 0xF) | (((h >> 2) & 3) << 4)) - 32
        q3 = ((b1 >> 4) | (((h >> 4) & 3) << 4)) - 32
        q4 = ((b2 >> 4) | (((h >> 6) & 3) << 4)) - 32
        base = nn * 128
        out[:, base + l]      = d * sc0[:, iss]     * q1.astype(np.float32)
        out[:, base + l + 32] = d * sc0[:, iss + 2] * q2.astype(np.float32)
        out[:, base + l + 64] = d * sc0[:, iss + 4] * q3.astype(np.float32)
        out[:, base + l + 96] = d * sc0[:, iss + 6] * q4.astype(np.float32)
    return out.ravel()[:n]

DEQ = {6: deq_q5_0, 8: deq_q8_0, 12: deq_q4_k, 13: deq_q5_k, 14: deq_q6_k}

# The three below are vectorised: their tensors in a real file run to tens
# of millions of elements. Each still follows ggml's scalar dequantize_row_*
# step for step, only over every block at once.
def deq_q3_k(blk, n):
    nb = n // 256
    B = np.frombuffer(blk, dtype=np.uint8, count=nb*110).reshape(nb, 110)
    hm = B[:, 0:32]; qs = B[:, 32:96]
    d = B[:, 108:110].copy().view('<f2').astype(np.float32)[:, 0]
    # ggml's aux[] shuffle, as written in dequantize_row_q3_K
    aux = np.zeros((nb, 4), dtype=np.uint32)
    aux[:, 0:3] = B[:, 96:108].copy().view('<u4')
    km1, km2 = np.uint32(0x03030303), np.uint32(0x0f0f0f0f)
    tmp = aux[:, 2].copy()
    a0 = aux[:, 0].copy(); a1 = aux[:, 1].copy()
    aux[:, 2] = ((a0 >> 4) & km2) | (((tmp >> 4) & km1) << 4)
    aux[:, 3] = ((a1 >> 4) & km2) | (((tmp >> 6) & km1) << 4)
    aux[:, 0] = (a0 & km2) | (((tmp >> 0) & km1) << 4)
    aux[:, 1] = (a1 & km2) | (((tmp >> 2) & km1) << 4)
    scales = aux.view(np.int8).astype(np.int32)            # (nb, 16)
    out = np.zeros((nb, 256), dtype=np.float32)
    isc = 0; m = 1; y = 0
    for nn in range(2):
        q = qs[:, nn*32:(nn+1)*32].astype(np.int32); shift = 0
        for j in range(4):
            for h in range(2):
                dl = d * (scales[:, isc] - 32).astype(np.float32); isc += 1
                k = slice(h*16, h*16+16)
                v = ((q[:, k] >> shift) & 3) - np.where(hm[:, k] & m, 0, 4)
                out[:, y:y+16] = dl[:, None] * v.astype(np.float32); y += 16
            shift += 2; m <<= 1
    return out.reshape(-1)

KV_IQ4NL = np.array([-127, -104, -83, -65, -49, -35, -22, -10, 1, 13, 25, 38, 53, 69, 89, 113],
                    dtype=np.float32)

def deq_iq4_nl(blk, n):
    nb = n // 32
    B = np.frombuffer(blk, dtype=np.uint8, count=nb*18).reshape(nb, 18)
    d = B[:, 0:2].copy().view('<f2').astype(np.float32)
    qs = B[:, 2:18]
    out = np.zeros((nb, 32), dtype=np.float32)
    out[:, 0:16] = d * KV_IQ4NL[qs & 0xF]
    out[:, 16:32] = d * KV_IQ4NL[qs >> 4]
    return out.reshape(-1)

def deq_iq4_xs(blk, n):
    nb = n // 256
    B = np.frombuffer(blk, dtype=np.uint8, count=nb*136).reshape(nb, 136)
    d = B[:, 0:2].copy().view('<f2').astype(np.float32)[:, 0]
    sh = B[:, 2:4].copy().view('<u2').astype(np.int32)[:, 0]
    sl = B[:, 4:8].astype(np.int32); qs = B[:, 8:136]
    out = np.zeros((nb, 256), dtype=np.float32)
    for ib in range(8):
        ls = ((sl[:, ib//2] >> 4*(ib%2)) & 0xF) | (((sh >> 2*ib) & 3) << 4)
        dl = d * (ls - 32).astype(np.float32)
        q = qs[:, ib*16:(ib+1)*16]
        out[:, ib*32:ib*32+16] = dl[:, None] * KV_IQ4NL[q & 0xF]
        out[:, ib*32+16:ib*32+32] = dl[:, None] * KV_IQ4NL[q >> 4]
    return out.reshape(-1)


def deq_f16(blk, n):
    return np.frombuffer(blk, dtype='<f2', count=n).astype(np.float32)

DEQ.update({1: deq_f16, 11: deq_q3_k, 20: deq_iq4_nl, 23: deq_iq4_xs})
