// packages/gguf/src/gguf.nu — a bulletproof GGUF container parser.
//
// GGUF is the ggml-ecosystem tensor container (llama.cpp, whisper.cpp,
// stable-diffusion.cpp): a little-endian header, typed metadata
// key/values, a tensor table, then an aligned data section. This module
// parses versions 2 and 3, mmap-backed, without ever loading tensor
// data into memory — tensor bytes are addressed lazily straight out of
// the mapping.
//
// Trust model: the file is UNTRUSTED input. Every count, length and
// offset is validated against the actual file size BEFORE any
// allocation or read depends on it; allocations are proportional to
// bytes actually consumed from the file, never to what a header merely
// claims. A malformed or truncated file is an error, never a crash, a
// hang, or an unbounded allocation.
//
//   ( gguf_open path )                → !Gguf String     mmap + parse; a
//                                       split model's files beside it joined
//   ( gguf_open_parts paths )         → !Gguf String     a split model from
//                                       its files, wherever they are
//   ( gguf_split_count g ) ( gguf_parts_missing g )   → i
//   ( gguf_split_path path k n )      → String  file k's gguf-split name
//   ( gguf_parse_bytes data )         → !Gguf String     parse a buffer
//                                       (the Gguf keeps `data`)
//   ( gguf_close g )                  → v   early release (optional)
//   ( gguf_kvs g ) ( gguf_tensors g ) → the metadata / tensor tables (copies)
//   ( gguf_kv_at g idx )              → ?GgufKv   one metadata entry
//   ( gguf_tensor_at g idx )          → ?GgufTensor   one tensor's record
//   ( gguf_kv_int_at g key at def )   → i   entry `at` of an int array KV
//   ( gguf_version g ) ( gguf_align g ) ( gguf_data_size g )   → i
//   ( gguf_n_kv g ) ( gguf_n_tensors g )            → i
//   ( gguf_find_kv g key )            → i   index, -1 when absent
//   ( gguf_kv_int_or g key def )      → i   any int/bool-typed KV
//   ( gguf_kv_f_or g key def )        → f   f32/f64-typed KV
//   ( gguf_kv_str_or g key def )      → s   BORROWED from g
//   ( gguf_find_tensor g name )       → i   index, -1 when absent
//   ( gguf_tensor_bytes g t )         → ( Slice u )  a tensor's bytes, a
//                                       view held to `g`
//   ( gguf_tensor_willneed g t off n ) → v  read bytes of t ahead (a hint)
//   ( gguf_tensor_dontneed g t off n ) → v  drop them from the resident set
//   ( gguf_tensor_direct g t )        → ?PFile  its file, for reads past
//                                       the page cache; gguf_tensor_pos g t
//                                       → i is where in it t starts
//   ( gguf_tensor_ptr g t )           → *u  raw: their address
//   ( gguf_type_name t ) ( gguf_type_blck t ) ( gguf_type_size t )
//
// Layout invariants enforced at parse time: magic, version ∈ {2,3},
// sane KV/tensor counts, in-bounds strings, no nested arrays, unique
// KV keys and tensor names, power-of-two alignment, dims ≥ 1 with
// overflow-checked element counts, aligned tensor offsets, and every
// sizable tensor fully inside the data section.
//
// A Gguf is a handle: every copy is the same open file, and the last
// owner unmaps it (or lets go of the buffer it was parsed from). Nothing
// here is released by hand.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/mmap.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

// ── GGUF metadata value types (spec) ────────────────────────────────
: i GGUF_VT_U8 0
: i GGUF_VT_I8 1
: i GGUF_VT_U16 2
: i GGUF_VT_I16 3
: i GGUF_VT_U32 4
: i GGUF_VT_I32 5
: i GGUF_VT_F32 6
: i GGUF_VT_BOOL 7
: i GGUF_VT_STR 8
: i GGUF_VT_ARR 9
: i GGUF_VT_U64 10
: i GGUF_VT_I64 11
: i GGUF_VT_F64 12

// ── ggml tensor types ───────────────────────────────────────────────
// Name for a ggml type id; `?` for ids this parser has no name for.
@ gguf_type_name i t → s {
    ? == t 0 { ^ `F32` } {}
    ? == t 1 { ^ `F16` } {}
    ? == t 2 { ^ `Q4_0` } {}
    ? == t 3 { ^ `Q4_1` } {}
    ? == t 6 { ^ `Q5_0` } {}
    ? == t 7 { ^ `Q5_1` } {}
    ? == t 8 { ^ `Q8_0` } {}
    ? == t 9 { ^ `Q8_1` } {}
    ? == t 10 { ^ `Q2_K` } {}
    ? == t 11 { ^ `Q3_K` } {}
    ? == t 12 { ^ `Q4_K` } {}
    ? == t 13 { ^ `Q5_K` } {}
    ? == t 14 { ^ `Q6_K` } {}
    ? == t 15 { ^ `Q8_K` } {}
    ? == t 16 { ^ `IQ2_XXS` } {}
    ? == t 17 { ^ `IQ2_XS` } {}
    ? == t 18 { ^ `IQ3_XXS` } {}
    ? == t 19 { ^ `IQ1_S` } {}
    ? == t 20 { ^ `IQ4_NL` } {}
    ? == t 21 { ^ `IQ3_S` } {}
    ? == t 22 { ^ `IQ2_S` } {}
    ? == t 23 { ^ `IQ4_XS` } {}
    ? == t 24 { ^ `I8` } {}
    ? == t 25 { ^ `I16` } {}
    ? == t 26 { ^ `I32` } {}
    ? == t 27 { ^ `I64` } {}
    ? == t 28 { ^ `F64` } {}
    ? == t 29 { ^ `IQ1_M` } {}
    ? == t 30 { ^ `BF16` } {}
    ^ `?`
}

// Elements per quantisation block; 0 when this parser cannot size the
// type (unknown or not-yet-tabled id — such tensors are still listed,
// but their byte extent cannot be verified or dequantised).
@ gguf_type_blck i t → i {
    ? | | == t 0 == t 1 | == t 24 | == t 25 | == t 26 | == t 27 | == t 28 == t 30 { ^ 1 } {}
    ? | | == t 2 == t 3 | == t 6 | == t 7 | == t 8 | == t 9 == t 20 { ^ 32 } {}
    ? | | == t 10 == t 11 | == t 12 | == t 13 | == t 14 | == t 15 == t 23 { ^ 256 } {}
    ^ 0
}

// Bytes per quantisation block; 0 when unknown (pairs with gguf_type_blck).
@ gguf_type_size i t → i {
    ? == t 0 { ^ 4 } {}
    ? == t 1 { ^ 2 } {}
    ? == t 2 { ^ 18 } {}
    ? == t 3 { ^ 20 } {}
    ? == t 6 { ^ 22 } {}
    ? == t 7 { ^ 24 } {}
    ? == t 8 { ^ 34 } {}
    ? == t 9 { ^ 36 } {}
    ? == t 10 { ^ 84 } {}
    ? == t 11 { ^ 110 } {}
    ? == t 12 { ^ 144 } {}
    ? == t 13 { ^ 176 } {}
    ? == t 14 { ^ 210 } {}
    ? == t 15 { ^ 292 } {}
    ? == t 20 { ^ 18 } {}
    ? == t 23 { ^ 136 } {}
    ? == t 24 { ^ 1 } {}
    ? == t 25 { ^ 2 } {}
    ? == t 26 { ^ 4 } {}
    ? == t 27 { ^ 8 } {}
    ? == t 28 { ^ 8 } {}
    ? == t 30 { ^ 2 } {}
    ^ 0
}

// ── parsed structures ───────────────────────────────────────────────

// One metadata key/value. `vt` discriminates which payload field holds
// the value: int family (u8..u64/i64/bool) → ival, f32/f64 → fval,
// string → sval, array → atype + one of ai/af/astr.
: GgufKv {
    String key
    i vt
    i ival
    f fval
    String sval
    i atype
    ( Vec i ) ai
    ( Vec f ) af
    ( Vec String ) astr
}

// One tensor-table entry. `offset` is RELATIVE to the data section
// (exactly as stored in the file); absolute bytes are reached through
// gguf_tensor_ptr. nbytes is -1 when the type cannot be sized.
: GgufTensor {
    String name
    i gtype
    i nd
    i d0
    i d1
    i d2
    i d3
    i nelems
    i offset
    i nbytes
    i part  // which file of a split model holds the bytes (0: the first)
}

: GgufImpl {
    i version
    i align
    ( Vec GgufKv ) kvs
    ( Vec GgufTensor ) tensors
    i data_off
    i data_size
    MappedFile file  // the bytes: a mapping, or a buffer read whole
    // a split model's other files (gguf-split's -0000k-of-0000N.gguf),
    // each parsed and checked on its own; their tensors are in `tensors`
    // with `part` k reading the bytes of more[k-1]
    ( Vec Gguf ) more
    // the file `file` maps, for reads past the mapping (gguf_direct): its
    // path, and what it was when it was mapped (none for bytes in memory)
    ( Vec GgufSrc ) src
}

: GgufSrc { String path FileStat st }

// A Gguf is a handle on its state in an Arc (stdlib/std/arc.nu), frozen
// once parsed: every copy is the same open file, and the last owner lets
// go of the mapping.
: Gguf { ( Arc GgufImpl ) a }

@ Gguf_share Gguf h → Gguf { ^ @ Gguf { ( arc_clone [GgufImpl] . h a ) } }

@ Gguf_drop sink Gguf h → v {}

// A container with nothing in it: no metadata, no tensors, no bytes. What
// an engine record holds before its model file is opened.
@ gguf_empty → Gguf {
    ^ @ Gguf { ( arc_new [GgufImpl] @ GgufImpl { 0 0 ( vec_new [GgufKv] ) ( vec_new [GgufTensor] ) 0 0 ( mapped_of_bytes ( vec_new [u] ) ) ( vec_new [Gguf] ) ( vec_new [GgufSrc] ) } ) }
}

// ── bounded little-endian cursor over the mapping ───────────────────
// Every read checks the remaining byte budget first; the first
// out-of-bounds read latches `fail` and all subsequent reads return
// zero values, so a parse can run to a checkpoint and test `fail` once.
: GCur {
    ( Slice u ) p
    i n
    i off
    b fail
}

@ __gc_rem inout GCur c → i { ^ - . c n . c off }

// Overflow-safe budget check: compares k against (n - off), never
// forms off + k (a huge attacker-chosen k must not wrap negative).
@ __gc_need inout GCur c i k → b {
    ? . c fail { ^ F } {}
    ? | < k 0 > k - . c n . c off { = . c fail T ^ F } {}
    ^ T
}

@ __gc_u8 inout GCur c → i {
    ? ( __gc_need c 1 ) {} { ^ 0 }
    : i v # i ( slice_at [u] . c p . c off )
    = . c off + . c off 1
    ^ v
}

@ __gc_u16 inout GCur c → i {
    ? ( __gc_need c 2 ) {} { ^ 0 }
    : i o . c off
    = . c off + o 2
    ^ ( slice_u16_le . c p o )
}

@ __gc_u32 inout GCur c → i {
    ? ( __gc_need c 4 ) {} { ^ 0 }
    : i o . c off
    = . c off + o 4
    ^ ( slice_u32_le . c p o )
}

// Reads 8 bytes as i64 (two's-complement bit pattern). GGUF stores
// u64 here; a value ≥ 2^63 surfaces as negative and is rejected by
// the `< 0` validations at every use site.
@ __gc_u64 inout GCur c → i {
    : i lo ( __gc_u32 c )
    : i hi ( __gc_u32 c )
    ^ | lo << hi 32
}

// Length-prefixed GGUF string. `maxlen` caps the accepted length
// (keys/names are identifier-sized; general values are bounded by the
// remaining file bytes anyway). `forbid_nul` rejects embedded NULs —
// required for keys and tensor names which flow into C-string
// comparisons; value strings keep arbitrary bytes.
@ __gc_str inout GCur c i maxlen b forbid_nul → String {
    : i len ( __gc_u64 c )
    ? . c fail { ^ ( string_new ) } {}
    ? | < len 0 > len maxlen { = . c fail T ^ ( string_new ) } {}
    ? ( __gc_need c len ) {} { ^ ( string_new ) }
    : ( Slice u ) w ( slice_window [u] . c p . c off len )
    ? forbid_nul {
        : ~ i j 0
        ~ < j len {
            ? == ( slice_at [u] w j ) 0 { = . c fail T = j len } { = j + j 1 }
        }
    } {}
    ? . c fail { ^ ( string_new ) } {}
    : String out ( string_new )
    ( string_push_window out w 0 len )
    = . c off + . c off len
    ^ out
}

// ── typed value readers ─────────────────────────────────────────────

// Fixed byte size of a SCALAR value type; 0 for string/array/unknown.
@ __g_vt_size i vt → i {
    ? | == vt 0 == vt 1 { ^ 1 } {}
    ? | == vt 2 == vt 3 { ^ 2 } {}
    ? | == vt 4 | == vt 5 == vt 6 { ^ 4 } {}
    ? == vt 7 { ^ 1 } {}
    ? | == vt 10 | == vt 11 == vt 12 { ^ 8 } {}
    ^ 0
}

@ __g_read_int inout GCur c i vt → i {
    ? == vt 0 { ^ ( __gc_u8 c ) } {}
    ? == vt 1 {
        : i x ( __gc_u8 c )
        ^ ? > x 127 - x 256 x
    } {}
    ? == vt 2 { ^ ( __gc_u16 c ) } {}
    ? == vt 3 {
        : i x ( __gc_u16 c )
        ^ ? > x 32767 - x 65536 x
    } {}
    ? == vt 4 { ^ ( __gc_u32 c ) } {}
    ? == vt 5 {
        : i x ( __gc_u32 c )
        ^ ? > x 2147483647 - x 4294967296 x
    } {}
    ? == vt 7 {
        : i x ( __gc_u8 c )
        ^ ? != x 0 1 0
    } {}
    ? | == vt 10 == vt 11 { ^ ( __gc_u64 c ) } {}
    = . c fail T
    ^ 0
}

@ __g_read_f inout GCur c i vt → f {
    ? == vt 6 {
        : i bits ( __gc_u32 c )
        ^ # f ( bits_to_f32 bits )
    } {}
    ? == vt 12 { ^ ( bits_to_f64 ( __gc_u64 c ) ) } {}
    = . c fail T
    ^ 0.0
}

@ __g_int_vt i vt → b {
    ^ | | == vt 0 == vt 1 | == vt 2 | == vt 3 | == vt 4 | == vt 5 | == vt 7 | == vt 10 == vt 11
}

// ── KV / tensor entry parsers ───────────────────────────────────────
// Both always return a fully-initialised value (owned fields present
// even on failure) so error paths free exactly one shape.

@ __g_parse_kv inout GCur c → GgufKv {
    : String key ( __gc_str c 65536 T )
    : i vt ( __gc_u32 c )
    : ~ i ival 0
    : ~ f fval 0.0
    // string payload read in-place at declaration: a `= sval …`
    // reassignment would leak the initial empty String
    : String sval ? & ! . c fail == vt 8 ( __gc_str c ( __gc_rem c ) F ) ( string_new )
    : ~ i atype -1
    : ( Vec i ) ai ( vec_new [i] )
    : ( Vec f ) af ( vec_new [f] )
    : ( Vec String ) astr ( vec_new [String] )
    ? | . c fail == vt 8 {} {
        {
            ? == vt 9 {
                = atype ( __gc_u32 c )
                : i cnt ( __gc_u64 c )
                ? | . c fail < cnt 0 { = . c fail T } {
                    ? == atype 8 {
                        // string array: each element consumes ≥ 8 bytes
                        ? > cnt / ( __gc_rem c ) 8 { = . c fail T } {
                            : ~ i j 0
                            ~ & < j cnt ! . c fail {
                                ( vec_push [String] astr ( __gc_str c ( __gc_rem c ) F ) )
                                = j + j 1
                            }
                        }
                    } {
                        : i esz ( __g_vt_size atype )
                        ? == esz 0 { = . c fail T } {
                            ? > cnt / ( __gc_rem c ) esz { = . c fail T } {
                                : ~ i j 0
                                ~ & < j cnt ! . c fail {
                                    ? | == atype 6 == atype 12 {
                                        ( vec_push [f] af ( __g_read_f c atype ) )
                                    } {
                                        ( vec_push [i] ai ( __g_read_int c atype ) )
                                    }
                                    = j + j 1
                                }
                            }
                        }
                    }
                }
            } {
                ? | == vt 6 == vt 12 {
                    = fval ( __g_read_f c vt )
                } {
                    ? ( __g_int_vt vt ) { = ival ( __g_read_int c vt ) } { = . c fail T }
                }
            }
        }
    }
    ^ @ GgufKv { key vt ival fval sval atype ai af astr }
}

// Per-dimension cap 2^48 and running-product cap 2^48 keep
// nelems * max-block-bytes (292) far away from i64 overflow.
@ __g_parse_tensor inout GCur c → GgufTensor {
    : String name ( __gc_str c 4096 T )
    : i nd ( __gc_u32 c )
    : ~ i d0 1
    : ~ i d1 1
    : ~ i d2 1
    : ~ i d3 1
    ? | . c fail | < nd 1 > nd 4 { = . c fail T } {
        : ~ i j 0
        ~ & < j nd ! . c fail {
            : i d ( __gc_u64 c )
            ? | < d 1 > d 281474976710656 { = . c fail T } {
                ? == j 0 { = d0 d } {
                    ? == j 1 { = d1 d } {
                        ? == j 2 { = d2 d } { = d3 d }
                    }
                }
            }
            = j + j 1
        }
    }
    : i gt ( __gc_u32 c )
    : i rel ( __gc_u64 c )
    : ~ i ne 0
    ? . c fail {} {
        = ne d0
        ? > ne / 281474976710656 d1 { = . c fail T } { = ne * ne d1 }
    }
    ? . c fail {} {
        ? > ne / 281474976710656 d2 { = . c fail T } { = ne * ne d2 }
    }
    ? . c fail {} {
        ? > ne / 281474976710656 d3 { = . c fail T } { = ne * ne d3 }
    }
    ? < rel 0 { = . c fail T } {}
    : ~ i nb -1
    : i blk ( gguf_type_blck gt )
    ? & ! . c fail > blk 0 {
        ? != % d0 blk 0 { = . c fail T } {
            = nb * / ne blk ( gguf_type_size gt )
        }
    } {}
    ^ @ GgufTensor { name gt nd d0 d1 d2 d3 ne rel nb 0 }
}

@ __g_errs s msg → !Gguf String {
    ^ @ !Gguf String { F ( string_from msg ) }
}

// ── the parser ──────────────────────────────────────────────────────
// Parses the metadata + tensor table of the bytes `file` holds; the Gguf
// keeps it for as long as the tensors are read.
@ __gguf_parse sink MappedFile file sink ( Vec GgufSrc ) src → !Gguf String {
    : ( Slice u ) p ( mapped_bytes file )
    : i n ( slice_len [u] p )
    ? < n 24 { ^ ( __g_errs `gguf: file too small to be GGUF (< 24 bytes)` ) } {}
    : ~ GCur c @ GCur { p n 0 F }
    : i m0 ( __gc_u8 c )
    : i m1 ( __gc_u8 c )
    : i m2 ( __gc_u8 c )
    : i m3 ( __gc_u8 c )
    ? | != m0 71 | != m1 71 | != m2 85 != m3 70 {
        ^ ( __g_errs `gguf: bad magic (not a GGUF file)` )
    } {}
    : i ver ( __gc_u32 c )
    ? == ver 1 {
        ^ ( __g_errs `gguf: version 1 is unsupported (legacy 32-bit layout); re-export as v2/v3` )
    } {}
    ? | < ver 2 > ver 3 {
        : String m ( string_from `gguf: unsupported version ` )
        ( string_push_int m ver )
        ^ @ !Gguf String { F m }
    } {}
    : i ntens ( __gc_u64 c )
    : i nkv ( __gc_u64 c )
    // Minimum encoded sizes (KV ≥ 12 bytes, tensor entry ≥ 32 bytes)
    // bound the counts by what the file could physically contain.
    ? | < nkv 0 > nkv / - n 24 12 {
        ^ ( __g_errs `gguf: absurd metadata count (corrupt or truncated file)` )
    } {}
    ? | < ntens 0 > ntens / - n 24 32 {
        ^ ( __g_errs `gguf: absurd tensor count (corrupt or truncated file)` )
    } {}

    // metadata key/values
    : ( Vec GgufKv ) kvs ( vec_new [GgufKv] )
    : ~ i k 0
    ~ & < k nkv ! . c fail {
        ( vec_push [GgufKv] kvs ( __g_parse_kv c ) )
        = k + k 1
    }
    ? . c fail {
        : String m ( string_from `gguf: corrupt or truncated metadata (kv #` )
        ( string_push_int m k )
        ( string_push_str m ` of ` )
        ( string_push_int m nkv )
        ( string_push_str m `)` )
        ^ @ !Gguf String { F m }
    } {}

    // unique keys (spec requirement; duplicates would make lookups lie)
    : ~ i dupk -1
    = k 0
    ~ < k ( vec_len [GgufKv] kvs ) {
        : ~ i j + k 1
        ~ < j ( vec_len [GgufKv] kvs ) {
            ?? ( vec_get [GgufKv] kvs k ) {
                T a → {
                    ?? ( vec_get [GgufKv] kvs j ) {
                        T b2 → {
                            ? ( string_eq . a key . b2 key ) { = dupk k } {}
                        }
                        F → {}
                    }
                }
                F → {}
            }
            = j + j 1
        }
        = k + k 1
    }
    ? >= dupk 0 {
        : ~ String m ( string_from `gguf: duplicate metadata key ` )
        ?? ( vec_get [GgufKv] kvs dupk ) {
            T a → { ( string_push_str m ( string_data . a key ) ) }
            F → {}
        }
        ^ @ !Gguf String { F m }
    } {}

    // alignment (general.alignment, any integer type; default 32)
    : ~ i align 32
    = k 0
    ~ < k ( vec_len [GgufKv] kvs ) {
        ?? ( vec_get [GgufKv] kvs k ) {
            T a → {
                ? & != ( nurl_str_eq ( string_data . a key ) `general.alignment` ) 0 ( __g_int_vt . a vt ) {
                    = align . a ival
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    ? | | < align 1 > align 1048576 != & align - align 1 0 {
        ^ ( __g_errs `gguf: invalid general.alignment (must be a power of two, 1..1048576)` )
    } {}

    // tensor table
    : ( Vec GgufTensor ) ts ( vec_new [GgufTensor] )
    = k 0
    ~ & < k ntens ! . c fail {
        ( vec_push [GgufTensor] ts ( __g_parse_tensor c ) )
        = k + k 1
    }
    ? . c fail {
        : String m ( string_from `gguf: corrupt or truncated tensor table (entry #` )
        ( string_push_int m k )
        ( string_push_str m ` of ` )
        ( string_push_int m ntens )
        ( string_push_str m `)` )
        ^ @ !Gguf String { F m }
    } {}

    // unique tensor names
    : ~ i dupt -1
    = k 0
    ~ < k ( vec_len [GgufTensor] ts ) {
        : ~ i j + k 1
        ~ < j ( vec_len [GgufTensor] ts ) {
            ?? ( vec_get [GgufTensor] ts k ) {
                T a → {
                    ?? ( vec_get [GgufTensor] ts j ) {
                        T b2 → {
                            ? ( string_eq . a name . b2 name ) { = dupt k } {}
                        }
                        F → {}
                    }
                }
                F → {}
            }
            = j + j 1
        }
        = k + k 1
    }
    ? >= dupt 0 {
        : ~ String m ( string_from `gguf: duplicate tensor name ` )
        ?? ( vec_get [GgufTensor] ts dupt ) {
            T a → { ( string_push_str m ( string_data . a name ) ) }
            F → {}
        }
        ^ @ !Gguf String { F m }
    } {}

    // data section start: metadata end rounded up to the alignment
    : i meta_end . c off
    : ~ i doff meta_end
    : i rem % meta_end align
    ? != rem 0 { = doff + meta_end - align rem } {}
    ? > doff n {
        ? == ntens 0 { = doff n } {
            ^ ( __g_errs `gguf: truncated before the tensor data section` )
        }
    } {}
    : i dsize - n doff

    // every sizable tensor must sit aligned and fully inside the data
    // section (offset compared against dsize first — no overflow path)
    : ~ i badt -1
    = k 0
    ~ < k ( vec_len [GgufTensor] ts ) {
        ?? ( vec_get [GgufTensor] ts k ) {
            T t → {
                ? != % . t offset align 0 { = badt k } {}
                ? > . t offset dsize { = badt k } {}
                ? & >= . t nbytes 0 > . t nbytes - dsize . t offset { = badt k } {}
            }
            F → {}
        }
        = k + k 1
    }
    ? >= badt 0 {
        : ~ String m ( string_from `gguf: tensor ` )
        ?? ( vec_get [GgufTensor] ts badt ) {
            T t → {
                ( string_push_str m ( string_data . t name ) )
                ( string_push_str m ` lies outside the data section (offset ` )
                ( string_push_int m . t offset )
                ( string_push_str m `, bytes ` )
                ( string_push_int m . t nbytes )
                ( string_push_str m `, data size ` )
                ( string_push_int m dsize )
                ( string_push_str m `)` )
            }
            F → {}
        }
        ^ @ !Gguf String { F m }
    } {}

    : Gguf h @ Gguf { ( arc_new [GgufImpl] @ GgufImpl { ver align kvs ts doff dsize file ( vec_new [Gguf] ) src } ) }
    ^ @ !Gguf String { T h }
}

// ── open / close ────────────────────────────────────────────────────

// Parse an in-memory GGUF image. The Gguf keeps `data` (its tensors are
// read out of it).
@ gguf_parse_bytes sink ( Vec u ) data → !Gguf String {
    ^ ( __gguf_parse ( mapped_of_bytes data ) ( vec_new [GgufSrc] ) )
}

// Let go of `g` now rather than at the end of its owner's scope; the last
// owner unmaps the file.
@ gguf_close sink Gguf g → v {}

// ── accessors ───────────────────────────────────────────────────────

@ gguf_version Gguf g__h → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ . g version
}

@ gguf_align Gguf g__h → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ . g align
}

@ gguf_n_kv Gguf g__h → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ ( vec_len [GgufKv] . g kvs )
}

// The metadata and tensor tables, as copies: a whole table, token arrays
// and all, every call. To read one entry, gguf_kv_at / gguf_kv_int_at.
@ gguf_kvs Gguf g__h → ( Vec GgufKv ) {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ . g kvs
}

@ gguf_tensors Gguf g__h → ( Vec GgufTensor ) {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ . g tensors
}

@ gguf_n_tensors Gguf g__h → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ ( vec_len [GgufTensor] . g tensors )
}

// The tensor bytes of every file the model's parts are in.
@ gguf_data_size Gguf g__h → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    : ~ i n . g data_size
    : ~ i k 0
    ~ < k ( vec_len [Gguf] . g more ) {
        = n + n ( gguf_data_size ( vec_at [Gguf] . g more k ) )
        = k + k 1
    }
    ^ n
}

@ gguf_find_kv Gguf g__h s key → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    : ~ i k 0
    : ~ i found -1
    ~ < k ( vec_len [GgufKv] . g kvs ) {
        ?? ( vec_get [GgufKv] . g kvs k ) {
            T a → {
                ? ( nurl_str_eq ( string_data . a key ) key ) { = found k = k ( vec_len [GgufKv] . g kvs ) } { = k + k 1 }
            }
            F → { = k + k 1 }
        }
    }
    ^ found
}

// Metadata entry `idx` (as gguf_find_kv numbers them), none past the end:
// a copy of that entry alone.
@ gguf_kv_at Gguf g__h i idx → ?GgufKv {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ ( vec_get [GgufKv] . g kvs idx )
}

// Tensor `idx` (as gguf_find_tensor numbers them), none past the end: a
// copy of that record alone — gguf_tensors copies the whole table, which
// a per-row read (gguf_dequant_range) cannot afford.
@ gguf_tensor_at Gguf g__h i idx → ?GgufTensor {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ ( vec_get [GgufTensor] . g tensors idx )
}

// Entry `at` of the integer array `key` (a per-layer value, such as
// gemma4's head_count_kv), the integer itself when `key` is a scalar, else
// `def` — absent, past the array's end, or not an integer.
@ gguf_kv_int_at Gguf g__h s key i at i def → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    : i idx ( gguf_find_kv g__h key )
    ? < idx 0 { ^ def } {}
    ?? ( vec_get [GgufKv] . g kvs idx ) {
        T a → {
            ? == . a vt 9 { ^ ?? ( vec_get [i] . a ai at ) { T x → x F → def } } {}
            ^ ? ( __g_int_vt . a vt ) . a ival def
        }
        F → { ^ def }
    }
}

@ gguf_kv_int_or Gguf g__h s key i def → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    : i idx ( gguf_find_kv g__h key )
    ? < idx 0 { ^ def } {}
    ?? ( vec_get [GgufKv] . g kvs idx ) {
        T a → { ^ ? ( __g_int_vt . a vt ) . a ival def }
        F → { ^ def }
    }
}

@ gguf_kv_f_or Gguf g__h s key f def → f {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    : i idx ( gguf_find_kv g__h key )
    ? < idx 0 { ^ def } {}
    ?? ( vec_get [GgufKv] . g kvs idx ) {
        T a → { ^ ? | == . a vt 6 == . a vt 12 . a fval def }
        F → { ^ def }
    }
}

// BORROWED: the returned s points into g (or is `def`); valid while
// the Gguf is. Do not free.
@ gguf_kv_str_or Gguf g__h s key s def → s {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    : i idx ( gguf_find_kv g__h key )
    ? < idx 0 { ^ def } {}
    ?? ( vec_get [GgufKv] . g kvs idx ) {
        T a → { ^ ? == . a vt 8 ( string_data . a sval ) def }
        F → { ^ def }
    }
}

@ gguf_find_tensor Gguf g__h s name → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    : ~ i k 0
    : ~ i found -1
    ~ < k ( vec_len [GgufTensor] . g tensors ) {
        ?? ( vec_get [GgufTensor] . g tensors k ) {
            T t → {
                ? ( nurl_str_eq ( string_data . t name ) name ) { = found k = k ( vec_len [GgufTensor] . g tensors ) } { = k + k 1 }
            }
            F → { = k + k 1 }
        }
    }
    ^ found
}

// A tensor's bytes inside the mapping of the file that holds them —
// t.nbytes of them, or everything to the end of that file's data section
// when its type cannot be sized — as a checked view that lives no longer
// than `g__h`.
@ gguf_tensor_bytes Gguf g__h GgufTensor t → ( Slice u ) {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ? > . t part 0 {
        : GgufImpl gp ( arc_get [GgufImpl] . ( vec_at [Gguf] . g more - . t part 1 ) a )
        ^ ( __gg_window gp t )
    } {}
    ^ ( __gg_window g t )
}

@ __gg_window GgufImpl g GgufTensor t → ( Slice u ) {
    : i rel . t offset
    : i n ? >= . t nbytes 0 . t nbytes - . g data_size rel
    ^ ( slice_window [u] ( mapped_bytes . g file ) + . g data_off rel n )
}

// Ask for bytes [off, off + n) of tensor t before they are read (a hint
// to the file that holds them: stdlib/std/mmap.nu mapped_willneed).
@ gguf_tensor_willneed Gguf g__h GgufTensor t i off i n → v {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ? > . t part 0 {
        : GgufImpl gp ( arc_get [GgufImpl] . ( vec_at [Gguf] . g more - . t part 1 ) a )
        ( mapped_willneed . gp file + + . gp data_off . t offset off n )
        ^
    } {}
    ( mapped_willneed . g file + + . g data_off . t offset off n )
}

// Two stats of one file, unchanged between them.
@ __gg_same_file FileStat a FileStat b → b {
    ^ & & == . a dev . b dev == . a ino . b ino & == . a size . b size & == . a mtime . b mtime == . a mtime_ns . b mtime_ns
}

// The file that holds tensor t's bytes, from gguf_tensor_pos on, opened for
// reads past the page cache (stdlib/std/pfile.nu PFILE_READ_DIRECT: offsets,
// lengths and memory in whole PFILE_DIRECT_ALIGNs) — for a loader whose
// reads the cache would only copy. None when the file cannot be read again
// as it was opened: its path names another file now, or a changed one, or
// the container was parsed from bytes in memory.
@ gguf_tensor_direct Gguf g__h GgufTensor t → ?PFile {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ? > . t part 0 {
        : GgufTensor t0 @ GgufTensor { ( string_new ) 0 0 0 0 0 0 0 0 0 0 }
        ^ ( gguf_tensor_direct ( vec_at [Gguf] . g more - . t part 1 ) t0 )
    } {}
    ?? ( vec_get [GgufSrc] . g src 0 ) {
        T x → {
            ?? ( pfile_open ( string_data . x path ) PFILE_READ_DIRECT ) {
                T f → {
                    ?? ( pfile_stat f ) {
                        T now → { ? ( __gg_same_file . x st now ) { ^ @ ?PFile { T f } } {} }
                        F _ → {}
                    }
                }
                F _ → {}
            }
        }
        F → {}
    }
    ^ @ ?PFile { F }
}

// Where tensor t's bytes start in its file (gguf_tensor_direct's; . t part
// says which of a split model's).
@ gguf_tensor_pos Gguf g__h GgufTensor t → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ? > . t part 0 {
        : GgufImpl gp ( arc_get [GgufImpl] . ( vec_at [Gguf] . g more - . t part 1 ) a )
        ^ + . gp data_off . t offset
    } {}
    ^ + . g data_off . t offset
}

// Done with bytes [off, off + n) of tensor t in this process (copied to a
// device): out of its resident set, still in the page cache (stdlib
// mapped_dontneed).
@ gguf_tensor_dontneed Gguf g__h GgufTensor t i off i n → v {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ? > . t part 0 {
        : GgufImpl gp ( arc_get [GgufImpl] . ( vec_at [Gguf] . g more - . t part 1 ) a )
        ( mapped_dontneed . gp file + + . gp data_off . t offset off n )
        ^
    } {}
    ( mapped_dontneed . g file + + . g data_off . t offset off n )
}

// Their address, for a device upload. raw: the caller keeps `g__h` alive
// while it is used; the length is t.nbytes (when ≥ 0).
raw @ gguf_tensor_ptr Gguf g__h GgufTensor t → *u {
    ^ ( slice_data [u] ( gguf_tensor_bytes g__h t ) )
}

// ── opening a model: one file, or the files of a split one ─────────

// A mapped open (stdlib/std/mmap.nu: POSIX, Windows, the unikernel); on
// wasm, which maps no files, the whole file is read into a buffer the Gguf
// owns — correct everywhere, lazy where it matters. The first file of a
// split model (gguf-split's NAME-00001-of-0000N.gguf) is joined with the
// others when they lie beside it under their own names; where they do not
// (a content-addressed cache), gguf_parts_missing says how many are absent
// and gguf_open_parts joins them from wherever they are.
@ gguf_open s path → !Gguf String {
    : ~ Gguf g ?? ( __gguf_open1 path ) { T g0 → g0 F e → { ^ @ !Gguf String { F e } } }
    : i nsp ( gguf_split_count g )
    ? < nsp 2 { ^ @ !Gguf String { T g } } {}
    : ( Vec String ) paths ( vec_new [String] )
    ( vec_push [String] paths ( string_from path ) )
    : ~ i k 1
    : ~ b all T
    ~ & all < k nsp {
        : String sib ( gguf_split_path path k nsp )
        ? & > ( string_len sib ) 0 ( file_exists ( string_data sib ) ) { ( vec_push [String] paths sib ) } { = all F }
        = k + k 1
    }
    ? all {} { ^ @ !Gguf String { T g } }
    ^ ( gguf_open_parts paths )
}

@ __gguf_open1 s path → !Gguf String {
    : ( Vec GgufSrc ) src ( vec_new [GgufSrc] )
    : !FileStat IoErr was ( fs_stat path )
    ?? ( file_map path ) {
        T m → {
            // (the same file before the mapping and after it: the mapped one)
            ?? was {
                T a → {
                    ?? ( fs_stat path ) {
                        T b → { ? ( __gg_same_file a b ) { ( vec_push [GgufSrc] src @ GgufSrc { ( string_from path ) a } ) } {} }
                        F _ → {}
                    }
                }
                F _ → {}
            }
            ^ ( __gguf_parse m src )
        }
        F _ → {
            : String msg ( string_from `gguf: cannot open ` )
            ( string_push_str msg path )
            ^ @ !Gguf String { F msg }
        }
    }
}

// The name gguf-split gives file k (0-based) of n beside `path`, the
// first's (…-00001-of-0000n.gguf) — "" when `path` is not named so.
@ gguf_split_path s path i k i n → String {
    : String tail ( __gg_split_tail 1 n )
    : i lp ( nurl_str_len path )
    : i lt ( string_len tail )
    ? | < lp lt == 0 ( nurl_str_ends path ( string_data tail ) ) { ^ ( string_new ) } {}
    : String head ( string_substr ( string_from path ) 0 - lp lt )
    : ~ String out head
    ( string_push_str out ( string_data ( __gg_split_tail + k 1 n ) ) )
    ^ out
}

// "-0000k-of-0000n.gguf", both numbers five digits wide as gguf-split
// writes them.
@ __gg_split_tail i k i n → String {
    : ~ String o ( string_from `-` )
    ( __gg_push5 o k )
    ( string_push_str o `-of-` )
    ( __gg_push5 o n )
    ( string_push_str o `.gguf` )
    ^ o
}

@ __gg_push5 inout String o i v → v {
    : ~ i d 10000
    ~ > d 0 {
        ( string_push_char o + 48 % / v d 10 )
        = d / d 10
    }
}

// The number of files the model is split into (split.count; 1 for a
// model in one file).
@ gguf_split_count Gguf g__h → i {
    : i n ( gguf_kv_int_or g__h `split.count` 1 )
    ^ ? < n 1 1 n
}

// How many of a split model's files this Gguf lacks (0: all its tensors
// are here).
@ gguf_parts_missing Gguf g__h → i {
    : GgufImpl g ( arc_get [GgufImpl] . g__h a )
    ^ - - ( gguf_split_count g__h ) 1 ( vec_len [Gguf] . g more )
}

// A split model from its files, the first (the one with the metadata)
// first: each is parsed and checked on its own, is the part it says it is
// (split.no, split.count), and the tensors of all of them are one table —
// names unique across the files, as many as split.tensors.count says.
@ gguf_open_parts ( Vec String ) paths → !Gguf String {
    : i np ( vec_len [String] paths )
    ? < np 1 { ^ ( __g_errs `gguf: no files given` ) } {}
    : Gguf g0 ?? ( __gguf_open1 ( string_data ( vec_at [String] paths 0 ) ) ) { T g → g F e → { ^ @ !Gguf String { F e } } }
    : i nsp ( gguf_split_count g0 )
    ? != np nsp {
        : String m ( string_from `gguf: the model is split into ` )
        ( string_push_int m nsp )
        ( string_push_str m ` files; ` )
        ( string_push_int m np )
        ( string_push_str m ` given` )
        ^ @ !Gguf String { F m }
    } {}
    ? != ( gguf_kv_int_or g0 `split.no` 0 ) 0 {
        : String m ( string_from `gguf: ` )
        ( string_push_str m ( string_data ( vec_at [String] paths 0 ) ) )
        ( string_push_str m ` is not the first file of the model (split.no is not 0)` )
        ^ @ !Gguf String { F m }
    } {}
    : GgufImpl i0 ( arc_get [GgufImpl] . g0 a )
    : ( Vec GgufTensor ) ts ( vec_new [GgufTensor] )
    ( __gg_take_tensors ts g0 0 )
    : ( Vec Gguf ) more ( vec_new [Gguf] )
    : ~ i k 1
    ~ < k np {
        : s pk ( string_data ( vec_at [String] paths k ) )
        : Gguf gk ?? ( __gguf_open1 pk ) { T g → g F e → { ^ @ !Gguf String { F e } } }
        ? | != ( gguf_kv_int_or gk `split.no` -1 ) k != ( gguf_split_count gk ) nsp {
            : String m ( string_from `gguf: ` )
            ( string_push_str m pk )
            ( string_push_str m ` is not part ` )
            ( string_push_int m + k 1 )
            ( string_push_str m ` of ` )
            ( string_push_int m nsp )
            ( string_push_str m ` of this model` )
            ^ @ !Gguf String { F m }
        } {}
        ( __gg_take_tensors ts gk k )
        ( vec_push [Gguf] more gk )
        = k + k 1
    }
    : i want ( gguf_kv_int_or g0 `split.tensors.count` -1 )
    ? & >= want 0 != want ( vec_len [GgufTensor] ts ) {
        : String m ( string_from `gguf: the split model's files hold ` )
        ( string_push_int m ( vec_len [GgufTensor] ts ) )
        ( string_push_str m ` tensors; split.tensors.count says ` )
        ( string_push_int m want )
        ^ @ !Gguf String { F m }
    } {}
    // (names unique across the files, as within each)
    ?? ( __gg_dup_name ts ) {
        T dup → {
            : String m ( string_from `gguf: duplicate tensor name across the split files: ` )
            ( string_push_str m ( string_data dup ) )
            ^ @ !Gguf String { F m }
        }
        F → {}
    }
    ^ @ !Gguf String { T @ Gguf { ( arc_new [GgufImpl] @ GgufImpl { . i0 version . i0 align ( gguf_kvs g0 ) ts . i0 data_off . i0 data_size . i0 file more . i0 src } ) } }
}

// Every tensor record of part `k`'s file `g`, copied onto `ts` with its
// part number.
@ __gg_take_tensors ( Vec GgufTensor ) ts Gguf g i k → v {
    : ~ i j 0
    ~ < j ( gguf_n_tensors g ) {
        ?? ( gguf_tensor_at g j ) {
            T t0 → {
                : ~ GgufTensor t t0
                = . t part k
                ( vec_push [GgufTensor] ts t )
            }
            F → {}
        }
        = j + j 1
    }
}

// The first name two tensors share (none: every name once — an empty name
// is a name too), through a set of the names seen — linear in the table,
// which a split model makes thousands long.
@ __gg_dup_name ( Vec GgufTensor ) ts → ?String {
    : ( Set s ) seen ( set_new [s] )
    : ~ i k 0
    ~ < k ( vec_len [GgufTensor] ts ) {
        : s nm ( string_data . ( vec_at [GgufTensor] ts k ) name )
        ? ( set_add [s] seen nm \ s x → i { ^ ( hash_string x ) } \ s x s y → b { ^ != 0 ( nurl_str_eq x y ) } ) {} { ^ @ ?String { T ( string_from nm ) } }
        = k + k 1
    }
    ^ @ ?String { F }
}
