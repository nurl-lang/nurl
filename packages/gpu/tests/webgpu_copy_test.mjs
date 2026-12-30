// tests/webgpu_copy_test.mjs — wgpu_dtod against a device that is no more than
// its copies: like a real one it refuses a copy from a buffer into itself, for
// which the host must take a way round. Needs node, no WebGPU.
//   node tests/webgpu_copy_test.mjs
const log = [];
class Buf { constructor(size) { this.bytes = new Uint8Array(size); this.gone = false; } destroy() { this.gone = true; } }
const device = {
  addEventListener() {},
  createBuffer: ({ size }) => new Buf(size),
  createCommandEncoder: () => {
    const ops = [];
    return {
      copyBufferToBuffer(s, so, d, dst, n) {
        if (s === d) throw new Error("a copy from a buffer into itself");
        ops.push(() => { if (s.gone || d.gone) throw new Error("a buffer that is gone"); d.bytes.set(s.bytes.slice(so, so + n), dst); });
      },
      finish: () => ops,
    };
  },
  queue: {
    submit: (lists) => { for (const ops of lists) for (const op of ops) op(); },
    writeBuffer: (b, off, data) => { b.bytes.set(data, off); log.push(b); },
  },
};
globalThis.GPUBufferUsage = { STORAGE: 128, COPY_SRC: 4, COPY_DST: 8, UNIFORM: 64 };
Object.defineProperty(globalThis, "navigator", { value: { gpu: { requestAdapter: async () => ({ requestDevice: async () => device }) } }, configurable: true });
const { makeWebGPUHost } = await import("../web/webgpu.js");
const host = await makeWebGPUHost();
const memory = new WebAssembly.Memory({ initial: 1 });
host.bind({ exports: { memory } });
const w = host.imports;
const put = (h, v) => { new Uint8Array(memory.buffer).set(v, 0); w.wgpu_upload(h, 0n, BigInt(v.length)); return log.at(-1); };
let bad = 0;
const same = (what, got, want) => { if (String([...got]) === String(want)) console.log("  ok  " + what); else { bad++; console.log(`  FAIL ${what}: ${[...got]}`); } };

const a = w.wgpu_alloc(8n), b = w.wgpu_alloc(8n);
const A = put(a, [1, 2, 3, 4, 5, 6, 7, 8]), B = put(b, [0, 0, 0, 0, 0, 0, 0, 0]);
if (w.wgpu_dtod(b, a, 8n) !== 0n) bad++;
if (w.wgpu_dtod(a + 4n, a, 4n) !== 0n) bad++;
const c = w.wgpu_alloc(4n);
put(c, [0]);   // (an upload sends what is pending first)
same("from one buffer into another", B.bytes, [0, 0, 0, 0, 0, 0, 0, 0].map((_, i) => i + 1));
same("from a part of a buffer into another part", A.bytes, [1, 2, 3, 4, 1, 2, 3, 4]);
put(a, [1, 2, 3, 4, 5, 6, 7, 8]);
if (w.wgpu_dtod(a + 1n, a, 7n) !== 0n) bad++;
put(c, [0]);
same("between parts that overlap", A.bytes, [1, 1, 2, 3, 4, 5, 6, 7]);
console.log(bad ? "FAILED" : "ALL PASS");
process.exit(bad ? 1 : 0);
