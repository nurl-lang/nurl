# gguf

Read, verify, write and dequantise GGUF, the tensor container of
llama.cpp, whisper.cpp and stable-diffusion.cpp, in pure NURL with no
dependencies beyond the standard library.

**Status:** stable. **Requires:** NURL 0.106.0 or later.

## Install

```toml
[dependencies]
gguf = "^0.7"
```

```nurl
$ `deps/gguf/src/gguf.nu`
```

`gguf.nu` is the parser; `dequant.nu`, `quant.nu` and `write.nu` add
dequantisation, quantisation encoders and the writers. `nurlpkg install
gguf` installs the `gguf` command.

## Command line

```sh
$ gguf info model.gguf
GGUF v3 — 29 kv, 272 tensors, align 32, data 103668480 B, arch llama, name SmolLM

$ gguf tensors model.gguf | head -3
token_embd.weight             Q8_0 [576 49152] 30081024 B @ 0
blk.0.attn_norm.weight        F32  [576]           2304 B @ 30081024
blk.0.ffn_down.weight         Q6_K [1536 576]   725760 B @ 30083328

$ gguf kv model.gguf llama.context_length
llama.context_length = u32 2048

$ gguf verify model.gguf
OK — GGUF v3, 29 kv, 272 tensors, all offsets aligned, in-bounds and disjoint

$ gguf export model.gguf blk.0.attn_q.weight -o q.f32   # dequantised f32
wrote 331776 bytes of f32-LE
```

`gguf dump` prints the header, every metadata key and the tensor table.
`gguf gen sample.gguf` writes a reference file; `gguf selftest` writes,
parses and compares files bit for bit, a split model included.

## Example

```nurl params="i token"
$ `deps/gguf/src/gguf.nu`
$ `deps/gguf/src/dequant.nu`

?? ( gguf_open `model.gguf` ) {
    T g → {
        : i layers ( gguf_kv_int_or g `llama.block_count` 0 )
        : s arch ( gguf_kv_str_or g `general.architecture` `?` )   // borrowed

        : i ti ( gguf_find_tensor g `token_embd.weight` )
        // one row of a huge table — no full expansion
        ?? ( gguf_dequant_range g ti * token 576 576 ) {
            T row → {
                // 576 little-endian f32s, ready to upload
            }
            F e → { ( nurl_eprintln ( string_data e ) ) }
        }
    }
    F e → { ( nurl_eprintln ( string_data e ) ) }
}
```

## API

A `Gguf` is a handle: every copy is the same open file, and the last owner
unmaps it. `gguf_close`, `gw_free` and `gws_free` are optional early
releases (a streaming writer let go of before `gws_finish` closes its
file).

| | |
|---|---|
| `gguf_open path` → `!Gguf String` | map and parse the metadata and the tensor table; the other files of a split model beside it are joined |
| `gguf_open_parts paths` → `!Gguf String` | a split model (`NAME-00001-of-0000N.gguf` …) from its files, the first first |
| `gguf_split_count` / `gguf_parts_missing` / `gguf_split_path path k n` | split models: the file count, the files not joined, file k's name |
| `gguf_parse_bytes v` | parse a buffer (the `Gguf` keeps it) |
| `gguf_version` / `gguf_align` / `gguf_n_kv` / `gguf_n_tensors` / `gguf_data_size` | header facts |
| `gguf_kvs` / `gguf_tensors` | the metadata and tensor tables (copies) |
| `gguf_kv_at` / `gguf_tensor_at` | one entry of either table |
| `gguf_find_kv` / `gguf_kv_int_or` / `gguf_kv_f_or` / `gguf_kv_str_or` / `gguf_kv_int_at` | metadata lookups with a default |
| `gguf_find_tensor` / `gguf_tensor_bytes` | locate a tensor; its bytes as a view into the mapping |
| `gguf_tensor_willneed` / `gguf_tensor_dontneed` | page-cache hints for a byte range of a tensor |
| `gguf_tensor_direct` / `gguf_tensor_pos` | the file a tensor is in, opened for reads past the page cache (`PFILE_READ_DIRECT`), and where in it the tensor starts; none when the path no longer names the file that was mapped |
| `gguf_type_name` / `gguf_type_blck` / `gguf_type_size` | ggml type facts |
| `gguf_dequant g i` | whole tensor → little-endian f32 |
| `gguf_dequant_range g i first count` | a block-aligned slice — one row of a 4 GB table |
| `gguf_dequant_bytes gt src` | whole blocks of type `gt` out of a byte slice — rows a caller gathered |
| `gw_new` / `gw_kv_*` / `gw_tensor` / `gw_write` | build and emit a spec-exact GGUF v3 file |
| `gws_create` / `gws_kv_*` / `gws_tensor` / `gws_begin_data` / `gws_data` / `gws_finish` | the STREAMING writer: declare metadata + shapes, then stream payloads straight to disk — constant memory, any file size |
| `gq_f16_encode` / `gq_bf16_encode` / `gq_q8_0_encode` | f32-LE → tensor payload bytes (ggml reference quantisers, verified against the dequant oracle) |

**Formats.** GGUF versions 2 and 3. Metadata: all 13 value types,
arrays included. Tensors: every ggml type id is named and sized;
dequantisation covers F32, F64, F16, BF16, Q4_0, Q4_1, Q5_0, Q5_1, Q8_0,
the K-quants Q2_K, Q3_K, Q4_K, Q5_K and Q6_K, IQ4_NL and IQ4_XS, and MXFP4. A
tensor of another type is listed and verified, and dequantising it is an
error naming the type.

## Untrusted input

Every count, length and offset is checked against the real file size
before anything is allocated or read, and allocations are proportional to
the bytes consumed, not to what a header claims. Truncated files, keys
with embedded NULs, nested arrays, duplicate keys or tensor names, an
alignment that is not a power of two, unaligned, overlapping or
out-of-bounds tensors are each an error starting `gguf:`.

`gguf_open` maps the file and parses only the metadata and the tensor
table; tensor bytes are read in place from the mapping. On wasm, which
maps no files, the whole file is read into a buffer.

## Limits

- Quantisation encoders exist for F16, BF16 and Q8_0 only.
- Dequantisation is scalar, on the host.

## Tests

```sh
./tests/gguf_test.sh                    # offline
NURL_NET_TESTS=1 ./tests/gguf_test.sh   # also real models from Hugging Face
```

The script runs `gguf selftest` (the writer round-trips through the
parser bit for bit), the CLI on the sample file, a corruption battery
(truncations, absurd counts, bad offsets) and attack files written
independently in Python. With `python3` and NumPy, Q2_K, Q3_K and the IQ4
formats are compared with `tests/kquant_ref.py`, an independent decoder;
with `NURL_NET_TESTS=1`, the K-quants of a real Q4_K_M model are compared
with it and a real llama.cpp model is parsed and verified.
