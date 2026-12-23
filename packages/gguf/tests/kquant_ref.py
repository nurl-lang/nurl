# Independent ggml K-quant decoder straight from the GGUF bytes.
import struct, sys
import numpy as np

def read_gguf(path):
    d = np.memmap(path, dtype=np.uint8, mode='r')
    raw = bytes(d[:1<<26])  # a 250k-token vocabulary is past 4 MB of header
    off = 8
    nt, nkv = struct.unpack_from('<QQ', raw, off); off += 16
    def rs(off):
        n = struct.unpack_from('<Q', raw, off)[0]; off += 8
        return raw[off:off+n], off+n
    align = 32
    for _ in range(nkv):
        k, off = rs(off); vt = struct.unpack_from('<I', raw, off)[0]; off += 4
        if vt == 8: v, off = rs(off)
        elif vt == 9:
            at = struct.unpack_from('<I', raw, off)[0]; off += 4
            cnt = struct.unpack_from('<Q', raw, off)[0]; off += 8
            sz = {4:4,5:4,6:4,7:1,10:8,11:8,12:8,0:1,1:1,2:2,3:2}.get(at)
            if at == 8:
                for _ in range(cnt): _e, off = rs(off)
            else: off += sz*cnt
        elif vt in (4,5,6): off += 4
        elif vt == 7: off += 1
        elif vt in (10,11,12): off += 8
        elif vt in (0,1): off += 1
        elif vt in (2,3): off += 2
        if k == b'general.alignment': pass
    infos = []
    for _ in range(nt):
        nm, off = rs(off); nd = struct.unpack_from('<I', raw, off)[0]; off += 4
        dims = list(struct.unpack_from('<%dQ' % nd, raw, off)); off += 8*nd
        ty = struct.unpack_from('<I', raw, off)[0]; off += 4
        rel = struct.unpack_from('<Q', raw, off)[0]; off += 8
        infos.append((nm.decode(), dims, ty, rel))
    doff = (off + align - 1)//align*align
    return d, doff, infos

f16 = lambda b: np.frombuffer(b, dtype='<f2')[0].astype(np.float32)

def deq_q5_0(blk, n):
    out = np.zeros(n, dtype=np.float32)
    for i in range(n//32):
        b = blk[i*22:(i+1)*22]
        d = f16(b[0:2]); qh = int.from_bytes(b[2:6], 'little'); qs = b[6:22]
        for j in range(16):
            h0 = ((qh >> j) & 1) << 4
            h1 = ((qh >> (j+16)) & 1) << 4
            out[i*32+j]    = d * (((qs[j] & 0xF) | h0) - 16)
            out[i*32+16+j] = d * (((qs[j] >> 4)  | h1) - 16)
    return out

def deq_q8_0(blk, n):
    out = np.zeros(n, dtype=np.float32)
    for i in range(n//32):
        b = blk[i*34:(i+1)*34]
        d = f16(b[0:2]); q = np.frombuffer(b[2:34], dtype=np.int8)
        out[i*32:(i+1)*32] = d * q.astype(np.float32)
    return out

def get_scale_min_k4(j, sc):
    if j < 4: return sc[j] & 63, sc[j+4] & 63
    return (sc[j+4] & 0xF) | ((sc[j-4] >> 6) << 4), (sc[j+4] >> 4) | ((sc[j] >> 6) << 4)

def deq_q4_k(blk, n):
    out = np.zeros(n, dtype=np.float32); o = 0
    for i in range(n//256):
        b = blk[i*144:(i+1)*144]
        d = f16(b[0:2]); dmin = f16(b[2:4]); sc = b[4:16]; q = b[16:144]
        for sub in range(8):
            s, m = get_scale_min_k4(sub, sc)
            d1 = d * s; m1 = dmin * m
            half = sub // 2; hi = sub % 2
            for l in range(32):
                byte = q[half*32 + l]
                v = (byte >> 4) if hi else (byte & 0xF)
                out[o] = d1 * v - m1; o += 1
    return out

def deq_q5_k(blk, n):
    out = np.zeros(n, dtype=np.float32); o = 0
    for i in range(n//256):
        b = blk[i*176:(i+1)*176]
        d = f16(b[0:2]); dmin = f16(b[2:4]); sc = b[4:16]; qh = b[16:48]; q = b[48:176]
        for sub in range(8):
            s, m = get_scale_min_k4(sub, sc)
            d1 = d * s; m1 = dmin * m
            half = sub // 2; hi = sub % 2
            for l in range(32):
                byte = q[half*32 + l]
                v = (byte >> 4) if hi else (byte & 0xF)
                hbit = (qh[l] >> sub) & 1
                out[o] = d1 * (v + (hbit << 4)) - m1; o += 1
    return out

def deq_q6_k(blk, n):
    out = np.zeros(n, dtype=np.float32)
    for i in range(n//256):
        b = blk[i*210:(i+1)*210]
        ql = b[0:128]; qh = b[128:192]
        sc = np.frombuffer(b[192:208], dtype=np.int8); d = f16(b[208:210])
        for nn in range(2):
            for l in range(32):
                iss = l // 16
                qhv = qh[nn*32 + l]
                b1 = ql[nn*64 + l]; b2 = ql[nn*64 + l + 32]
                q1 = ((b1 & 0xF) | ((qhv & 3) << 4)) - 32
                q2 = ((b2 & 0xF) | (((qhv >> 2) & 3) << 4)) - 32
                q3 = ((b1 >> 4)  | (((qhv >> 4) & 3) << 4)) - 32
                q4 = ((b2 >> 4)  | (((qhv >> 6) & 3) << 4)) - 32
                base = i*256 + nn*128 + l
                out[base]      = d * sc[nn*8 + iss]     * q1
                out[base + 32] = d * sc[nn*8 + iss + 2] * q2
                out[base + 64] = d * sc[nn*8 + iss + 4] * q3
                out[base + 96] = d * sc[nn*8 + iss + 6] * q4
    return out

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

def deq_q2_k(blk, n):
    nb = n // 256
    B = np.frombuffer(blk, dtype=np.uint8, count=nb*84).reshape(nb, 84)
    sc = B[:, 0:16].astype(np.int32); qs = B[:, 16:80].astype(np.int32)
    d = B[:, 80:82].copy().view('<f2').astype(np.float32)[:, 0]
    dmin = B[:, 82:84].copy().view('<f2').astype(np.float32)[:, 0]
    out = np.zeros((nb, 256), dtype=np.float32)
    isc = 0; y = 0
    # dequantize_row_q2_K: two halves of 128, four shifts, two groups of 16
    for nn in range(2):
        q = qs[:, nn*32:(nn+1)*32]; shift = 0
        for j in range(4):
            for h in range(2):
                dl = d * (sc[:, isc] & 0xF).astype(np.float32)
                ml = dmin * (sc[:, isc] >> 4).astype(np.float32); isc += 1
                v = ((q[:, h*16:h*16+16] >> shift) & 3).astype(np.float32)
                out[:, y:y+16] = dl[:, None] * v - ml[:, None]; y += 16
            shift += 2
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

# MXFP4 (OCP microscaling, ggml's table): twice the E2M1 floats under one
# E8M0 exponent a block, 2^(e - 128)
KV_MXFP4 = np.array([0, 1, 2, 3, 4, 6, 8, 12, 0, -1, -2, -3, -4, -6, -8, -12], dtype=np.float32)
def deq_mxfp4(blk, n):
    nb = n // 32
    B = np.frombuffer(blk, dtype=np.uint8, count=nb*17).reshape(nb, 17)
    d = np.ldexp(np.float32(1.0), B[:, 0:1].astype(np.int32) - 128).astype(np.float32)
    qs = B[:, 1:17]
    out = np.zeros((nb, 32), dtype=np.float32)
    with np.errstate(over='ignore'):
        out[:, 0:16] = d * KV_MXFP4[qs & 0xF]
        out[:, 16:32] = d * KV_MXFP4[qs >> 4]
    # (ggml's zeros of the negative nibbles are plain zeros)
    return (out + np.float32(0.0)).reshape(-1)

DEQ = {39: deq_mxfp4, 6: deq_q5_0, 8: deq_q8_0, 10: deq_q2_k, 11: deq_q3_k, 12: deq_q4_k, 13: deq_q5_k, 14: deq_q6_k,
       20: deq_iq4_nl, 23: deq_iq4_xs}
BSZ = {39: 17, 6: 22, 8: 34, 10: 84, 11: 110, 12: 144, 13: 176, 14: 210, 20: 18, 23: 136}
BLK = {39: 32, 6: 32, 8: 32, 10: 256, 11: 256, 12: 256, 13: 256, 14: 256, 20: 32, 23: 256}

# Importable: the decoders above are reused by other references (the numpy
# forward pass reads K-quant weights through them), so the CLI entry point
# must not run on import.
if __name__ != '__main__':
    pass
else:
  data, doff, infos = read_gguf(sys.argv[1])
  want = sys.argv[2]
  for nm, dims, ty, rel in infos:
      if nm == want:
          n = int(np.prod(dims))
          blk = bytes(data[doff+rel: doff+rel + n * BSZ[ty] // BLK[ty]])
          out = DEQ[ty](blk, n)
          out.astype('<f4').tofile(sys.argv[3])
          print("%s type=%d n=%d" % (nm, ty, n))
          break
