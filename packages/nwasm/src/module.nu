// packages/nwasm/src/module.nu — WebAssembly binary decoder (pure NURL).
//
// Decodes a wasm32 module's structure: the magic/version header and the
// sections this runtime understands (type, function, table, memory, global,
// export, element, code, data). Imports and the custom/start sections are
// skipped. The byte cursor + LEB128 readers here are reused by the interpreter
// (interp.nu) to walk instruction streams.
//
// Memory model: a `Module` is a handle on the decoded module in an Arc
// (stdlib/std/arc.nu) — every copy is the same module, and the last owner
// releases it (module_free is an early release, optional). A `Wc` cursor is a
// plain value that owns nothing.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/core/slice.nu`

// ── byte cursor + LEB128 ─────────────────────────────────────────

// A cursor over bytes it does not own (the module image outlives it): a
// value in a mutable local, passed `inout`, so there is nothing to release.
// `len` is where the cursor's input ends (wc_eof / wc_avail; callers narrow
// it to one function body), `cap` the buffer's real end, which bounds every
// read — past it a read yields 0, as an out-of-range vec_get did.
: Wc { ( Slice u ) data i pos i len i cap b bad }

@ wc_new ( Vec u ) buf → Wc {
    : i n ( vec_len [u] buf )
    ^ @ Wc { ( slice_from_vec [u] buf ) 0 n n F }
}

// Nothing to release: a Wc owns no memory.
@ wc_free sink Wc c → v {}

@ wc_eof inout Wc c → b { ^ >= . c pos . c len }

@ wc_u8 inout Wc c → i {
    : i p . c pos
    = . c pos + p 1
    ? | < p 0 >= p . c cap { ^ 0 } {}
    ^ ( slice_byte . c data p )
}

@ wc_peek inout Wc c → i {
    : i p . c pos
    ? | < p 0 >= p . c cap { ^ 0 } {}
    ^ ( slice_byte . c data p )
}

// Unsigned LEB128 → i (NURL i is 64-bit, covers u32/u64).
//
// Only the first ten groups can carry a 64-bit value. A longer encoding
// is malformed wasm, and `<< x shift` with shift >= 64 is poison in LLVM
// (docs/spec.md, § operators) — a corrupted continuation byte turning a
// terminal group into a running one is exactly how a module reaches it.
// Groups past the tenth are consumed, so `pos` still lands after the
// encoding, but they contribute nothing: the value stays inside 64 bits
// and every caller's range check still sees a number it can judge.
inline @ wc_uleb inout Wc c → i {
    : ~ i result 0
    : ~ i shift 0
    : ~ b more T
    ~ more {
        : i b ( wc_u8 c )
        ? < shift 64 { = result | result << & b 127 shift } {}
        = shift + shift 7
        ? == 0 & b 128 { = more F } {}
    }
    ^ result
}

// Signed LEB128 → i (sign-extended).
@ wc_sleb inout Wc c → i {
    : ~ i result 0
    : ~ i shift 0
    : ~ i b 0
    : ~ b more T
    ~ more {
        = b ( wc_u8 c )
        ? < shift 64 { = result | result << & b 127 shift } {}
        = shift + shift 7
        ? == 0 & b 128 { = more F } {}
    }
    // sign-extend if the sign bit of the last group is set and we read < 64 bits
    ? & < shift 64 != 0 & b 64 { = result | result << -1 shift } {}
    ^ result
}

// The binary format's integers, strictly: a u32 takes five bytes at most and
// has no bit past the 32nd; a signed one of `bits` bits takes
// ceil(bits / 7) at most, and the bits of the last byte that lie past the
// value repeat its sign. What does not fit sets `bad`.
@ wc_u32 inout Wc c → i {
    : i at . c pos
    : i x ( wc_uleb c )
    : i n - . c pos at
    ? | > n 5 & == n 5 > x 4294967295 { = . c bad T } {}
    ^ x
}

@ wc_sint inout Wc c i bits → i {
    : i at . c pos
    : i x ( wc_sleb c )
    : i n - . c pos at
    : i most / + bits 6 7
    ? > n most { = . c bad T ^ x } {}
    ? & == n most <= . c pos . c cap {
        // the last byte's seven bits, `have` of them the value's
        : i last & 127 ( slice_byte . c data - . c pos 1 )
        : i have - bits * 7 - n 1
        : i top >> last - have 1
        ? & != top 0 != top - << 1 - 8 have 1 { = . c bad T } {}
    } {}
    ^ x
}

// Skip n bytes.
@ wc_skip inout Wc c i n → v { = . c pos + . c pos n }

// Bytes physically remaining in the input (never negative).
@ wc_avail inout Wc c → i { : i r - . c len . c pos ? < r 0 { ^ 0 } {} ^ r }

// ── module model ─────────────────────────────────────────────────

: FuncType { ( Vec i ) params ( Vec i ) results }

// A defined function: its type index, its declared (non-param) local valtypes
// expanded flat, and the [start,end) byte range of its instruction stream.
// A defined function: its declared locals are `nloc` in runs that start at
// byte `decl` (_func_locals), its instructions [code_start, code_end).
: WFunc { i typeidx i nloc i decl i code_start i code_end }

: WExport { ( Vec u ) name i kind i index }

// A data segment. Active (passive=0): copied to memory at `offset` during
// instantiation. Passive (passive=1): source material for memory.init only.
: DataSeg { i offset ( Vec u ) bytes i passive }

// An element segment: function indices (−1 = null ref). Active segments are
// applied to the table at decode; passive ones feed table.init; declared
// (and applied active) ones count as dropped at instantiation. `rtype` is the
// type of its references, 112 funcref or 111 externref.
: ElemSeg { ( Vec i ) funcs i passive i rtype }

// An owned byte buffer behind an opaque pointer (name-section entries).
: NameBuf { ( Vec u ) bytes }

// An imported function (the only import kind this runtime resolves): module +
// field name select the host (WASI) implementation; typeidx gives its
// signature. Non-function imports are a decode error (nothing satisfies them).
: WImport { ( Vec u ) module ( Vec u ) field i typeidx }

: ModuleImpl {
    ( Vec ( Box FuncType ) ) types
    ( Vec i ) functypes  // type index per defined function
    ( Vec ( Box WFunc ) ) funcs
    ( Vec ( Box WExport ) ) exports
    ( Vec u ) code  // the whole module byte image (functions index into it)
    i has_mem
    i mem_min  // initial pages (64 KiB each)
    i mem_max  // -1 when none is declared
    i mem_shared  // 1 = threads-proposal shared memory (max is mandatory)
    ( Vec ( Box DataSeg ) ) datas
    ( Vec i ) global_init  // initial value per global
    ( Vec i ) global_mut  // 1 if mutable
    ( Vec i ) global_type  // its value type
    i has_table
    ( Vec i ) table  // initial table image: function indices (−1 = null)
    i table_max  // declared table maximum, -1 when none is
    i table_type  // 112 funcref / 111 externref
    ( Vec ( Box ElemSeg ) ) elems  // element segments, in order
    ( Vec ( Box WImport ) ) imports  // imported functions, in index order
    i num_import_funcs  // imported funcs occupy func indices 0..n-1
    i start_func  // start-section function index (-1 = none)
    ( Vec i ) global_high  // the high half of a v128 global's first value, else 0
    i vglobals  // 1 when some global is a v128
    i has_vec  // 1 when a type names v128 or a function read so far has a 0xfd instruction
    i const_hi  // __const_expr's second result: the high half of a v128
    i ncode  // entries of the code section …
    i ndata  // … and of the data count section, -1 when there is none
    ( Vec i ) name_idx  // function indices with a "name"-section entry…
    ( Vec ( Box NameBuf ) ) name_str  // …and their names, parallel (sparse)
    b ok
    ( Vec u ) err
}

// A Module is a handle on its decoded state in an Arc (stdlib/std/arc.nu):
// every copy is the same module, and the last owner releases it.
: Module { ( Arc ModuleImpl ) a }

@ Module_share Module h → Module { ^ @ Module { ( arc_clone [ModuleImpl] . h a ) } }

@ Module_drop sink Module h → v {}

// The decoded state, read-only (a Module is frozen once decoded).
@ module_impl Module h → ModuleImpl { ^ ( arc_get [ModuleImpl] . h a ) }

// The decoded state's address, for the interpreter: it stays where it is, and
// an instance holds a share of the module for as long as it runs.
// SAFETY: only hands out the address. What is written through it is `has_vec`
// (validate_func), set to 1 when a function with vectors is met: one word that
// only ever gets that value, whichever thread is first.
unsafe @ _Module_ptr Module h → *ModuleImpl { ^ ( arc_ptr [ModuleImpl] . h a ) }

// The section records are boxed in their tables (a *FuncType, a *WFunc …
// into one stays put while the table grows); the last owner of the Module
// drops them with the tables.

// Let go of `m` now rather than at the end of its owner's scope.
@ module_free sink Module m → v {}

// Did the module decode? When not, module_err says why.
@ module_ok Module p__h → b {
    : ModuleImpl p ( module_impl p__h )
    ^ . p ok
}

// The decode error message (empty when module_ok) — the module's own bytes, lent.
@ module_err Module p__h → ( Vec u ) {
    : ModuleImpl p ( module_impl p__h )
    ^ . p err
}

// Imported functions occupy function indices 0 .. this-1.
@ module_num_import_funcs Module p__h → i {
    : ModuleImpl p ( module_impl p__h )
    ^ . p num_import_funcs
}

// Record a decode error (first error wins; the `=` frees the previous
// message once the new one is made).
@ __mod_err inout ModuleImpl m s msg → v {
    ? ! . m ok { ^ v } {}
    = . m ok F
    = . m err ( bytes_from_str msg )
}

// Validate a decoded count/length against the bytes physically remaining.
// A vector of `cnt` items needs at least `cnt` bytes (every element occupies
// ≥ 1 byte on the wire); a raw byte-length needs exactly `cnt` bytes. Anything
// larger than the remaining input is a hostile / truncated count — reject the
// module (recording the first error) and return 0 so the caller's loop does
// not allocate or iterate on it. This single discipline bounds every
// decode-time allocation and loop to the size of the input, closing the
// unbounded-allocation / count-overflow class.
@ __chk_count inout Wc c inout ModuleImpl m i cnt s what → i {
    ? | | < cnt 0 > cnt ( wc_avail c ) > . c pos . c len {
        ( __mod_err m what )
        ^ 0
    } {}
    ^ cnt
}

// ── types and names ─────────────────────────────────────────────

@ mod_isref i t → b { ^ | == t 112 == t 111 }

@ mod_isval i t → b { ^ | & >= t 123 <= t 127 ( mod_isref t ) }

@ __valtype inout Wc c inout ModuleImpl m → i {
    : i t ( wc_u8 c )
    ? ! ( mod_isval t ) { ( __mod_err m `malformed value type` ) } {}
    ? == t 123 { = . m has_vec 1 } {}
    ^ t
}

// Is the byte string UTF-8? (RFC 3629: no overlong form, no surrogate,
// nothing past U+10FFFF.)
@ __utf8 ( Vec u ) b → b {
    : i n ( vec_len [u] b )
    : ~ i k 0
    ~ < k n {
        : i x # i ( vec_at [u] b k )
        : i more ? < x 128 0 ? & >= x 194 <= x 223 1 ? == & x 240 224 2 ? & >= x 240 <= x 244 3 -1
        ? | < more 0 >= + k more n { ^ F } {}
        ? > more 0 {
            : i y # i ( vec_at [u] b + k 1 )
            : i lo ? == x 224 160 ? == x 240 144 128
            : i hi ? == x 237 159 ? == x 244 143 191
            ? | < y lo > y hi { ^ F } {}
        } {}
        : ~ i j 2
        ~ <= j more { ? != 128 & 192 # i ( vec_at [u] b + k j ) { ^ F } {} = j + j 1 }
        = k + + k more 1
    }
    ^ T
}

@ __name inout Wc c inout ModuleImpl m s what → ( Vec u ) {
    : i n ( __chk_count c m ( wc_u32 c ) what )
    : ( Vec u ) nm ( vec_with_cap [u] n )
    : ~ i a 0
    ~ < a n { ( vec_push [u] nm ( wc_u8 c ) ) = a + a 1 }
    ? ! ( __utf8 nm ) { ( __mod_err m `malformed UTF-8 encoding` ) } {}
    ^ nm
}

// functions the module has so far, imported ones included
@ __nfuncs inout ModuleImpl m → i { ^ + . m num_import_funcs ( vec_len [i] . m functypes ) }

// A constant expression of type `want`: one constant and `end`. Its value as
// a slot holds it: floats as their bit patterns, a null reference as -1. An
// imported global is all global.get could name, and there are none.
@ __le64 inout Wc c → i {
    : ~ i x 0
    : ~ i k 0
    ~ < k 8 { = x | x << ( wc_u8 c ) * k 8 = k + k 1 }
    ^ x
}

@ __const_expr inout Wc c inout ModuleImpl m i want → i {
    : i op ( wc_u8 c )
    : ~ i val 0
    : ~ i t 0
    = . m const_hi 0
    ? == op 65 { = val ( wc_sint c 32 ) = t 127 } {}
    ? == op 66 { = val ( wc_sint c 64 ) = t 126 } {}
    ? | == op 67 == op 68 {
        : i n ? == op 67 4 8
        : ~ i k 0
        ~ < k n { = val | val << ( wc_u8 c ) * k 8 = k + k 1 }
        = t ? == op 67 125 124
    } {}
    ? & == op 253 == 12 ( wc_peek c ) {  // v128.const
        ( wc_skip c 1 )
        = val ( __le64 c )
        = . m const_hi ( __le64 c )
        = t 123
    } {}
    ? == op 208 { = t ( wc_u8 c ) = val -1 ? ! ( mod_isref t ) { ( __mod_err m `malformed reference type` ) } {} } {}
    ? == op 210 {
        = val ( wc_u32 c ) = t 112
        ? | < val 0 >= val ( __nfuncs m ) { ( __mod_err m `unknown function` ) } {}
    } {}
    ? == op 35 { ( __mod_err m `constant expression uses global.get (imported globals unsupported)` ) } {}
    ? == op 11 { ( __mod_err m `type mismatch` ) } {}
    ? == t 0 { ( __mod_err m `constant expression required` ) ^ 0 } {}
    ? != t want { ( __mod_err m `type mismatch` ) } {}
    ? != 11 ( wc_u8 c ) { ( __mod_err m `constant expression required` ) } {}
    ^ val
}

// ── section decoders ─────────────────────────────────────────────

// The most parameters and the most results a function type may have, as in
// every other runtime (the WebAssembly JavaScript interface's limits). The
// predecoder and the JIT pack both counts into one word.
: i TYPE_MOST 1000

@ __read_functype inout Wc c inout ModuleImpl m → ( Box FuncType ) {
    ? != 96 ( wc_u8 c ) { ( __mod_err m `malformed function type` ) } {}
    : i np ( __chk_count c m ( wc_u32 c ) `bad param count` )
    ? > np TYPE_MOST { ( __mod_err m `function parameters count exceeds 1000` ) } {}
    : ( Vec i ) params ( vec_new [i] )
    : ~ i a 0
    ~ < a np { ( vec_push [i] params ( __valtype c m ) ) = a + a 1 }
    : i nr ( __chk_count c m ( wc_u32 c ) `bad result count` )
    ? > nr TYPE_MOST { ( __mod_err m `function results count exceeds 1000` ) } {}
    : ( Vec i ) results ( vec_new [i] )
    : ~ i b 0
    ~ < b nr { ( vec_push [i] results ( __valtype c m ) ) = b + b 1 }
    ^ ( box_new [FuncType] @ FuncType { params results } )
}

@ __decode_type_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad type count` )
    : ~ i k 0
    ~ < k n { ( vec_push [( Box FuncType )] . m types ( __read_functype c m ) ) = k + k 1 }
}

@ __decode_func_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad function count` )
    : ~ i k 0
    ~ < k n {
        : i ti ( wc_u32 c )
        ? | < ti 0 >= ti ( vec_len [( Box FuncType )] . m types ) { ( __mod_err m `unknown type` ) } {}
        ( vec_push [i] . m functypes ti )
        = k + k 1
    }
}

@ __decode_export_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad export count` )
    : ~ i k 0
    ~ < k n {
        : ( Vec u ) nm ( __name c m `bad export name length` )
        : i kind ( wc_u8 c )
        : i idx ( wc_u32 c )
        : i have ? == kind 0 ( __nfuncs m ) ? == kind 1 . m has_table ? == kind 2 . m has_mem ? == kind 3 ( vec_len [i] . m global_init ) -1
        ? < have 0 { ( __mod_err m `malformed export kind` ) } {
            ? | < idx 0 >= idx have {
                ( __mod_err m ? == kind 0 `unknown function` ? == kind 1 `unknown table` ? == kind 2 `unknown memory` `unknown global` )
            } {}
        }
        ( vec_push [( Box WExport )] . m exports ( box_new [WExport] @ WExport { nm kind idx } ) )
        = k + k 1
    }
    // each name once: sorted, two of the same stand side by side
    : ( Vec i ) by ( vec_new [i] )
    = k 0
    ~ < k ( vec_len [( Box WExport )] . m exports ) { ( vec_push [i] by k ) = k + k 1 }
    : ( Vec ( Box WExport ) ) ex . m exports
    ( sort_by [i] by \ i a i b → i { ^ ( __name_cmp ( __export_name ex a ) ( __export_name ex b ) ) } )
    = k 1
    ~ < k ( vec_len [i] by ) {
        ? ( bytes_eq ( __export_name ex ( vec_at [i] by - k 1 ) ) ( __export_name ex ( vec_at [i] by k ) ) ) { ( __mod_err m `duplicate export name` ) } {}
        = k + k 1
    }
}

@ __export_name ( Vec ( Box WExport ) ) ex i k → ( Vec u ) { ^ . ( box_get [WExport] ( vec_at [( Box WExport )] ex k ) ) name }

// byte strings in the order of a dictionary: < 0, 0, > 0
@ __name_cmp ( Vec u ) a ( Vec u ) b → i {
    : i na ( vec_len [u] a )
    : i nb ( vec_len [u] b )
    : ~ i k 0
    ~ & < k na < k nb {
        : i d - # i ( vec_at [u] a k ) # i ( vec_at [u] b k )
        ? != d 0 { ^ d } {}
        = k + k 1
    }
    ^ - na nb
}

// Start section: a function that takes and returns nothing.
@ __decode_start_sec inout Wc c inout ModuleImpl m → v {
    : i fx ( wc_u32 c )
    ? | < fx 0 >= fx ( __nfuncs m ) { ( __mod_err m `unknown function` ) ^ v } {}
    : i ti ? < fx . m num_import_funcs . ( box_get [WImport] ( vec_at [( Box WImport )] . m imports fx ) ) typeidx ( vec_at [i] . m functypes - fx . m num_import_funcs )
    : FuncType ft ( box_get [FuncType] ( vec_at [( Box FuncType )] . m types ti ) )
    ? != 0 + ( vec_len [i] . ft params ) ( vec_len [i] . ft results ) { ( __mod_err m `start function` ) } {}
    = . m start_func fx
}

// Memory section: limits (flag, min [, max]). Records the first memory.
// flag bit 0 = a maximum follows; bit 1 = SHARED (the threads proposal),
// where the maximum is mandatory because every thread must agree on where
// the buffer can end.
@ __decode_mem_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad memory count` )
    : ~ i k 0
    ~ < k n {
        : i flag ( wc_u8 c )
        ? > flag 3 { ( __mod_err m `malformed limits flags` ) } {}
        ? > k 0 { ( __mod_err m `multiple memories` ) } {}
        : ~ i mn ( wc_u32 c )
        : i mx ? != 0 & flag 1 ( wc_u32 c ) -1
        : i shared ? != 0 & flag 2 1 0
        ? & != 0 & flag 1 | < mx mn > mx 65536 {
            ( __mod_err m ? > mx 65536 `memory size must be at most 65536 pages (4GiB)` `size minimum must not be greater than maximum` )
        } {}
        ? & != shared 0 < mx 0 { ( __mod_err m `shared memory without a maximum` ) } {}
        // wasm32 caps a memory at 65536 pages (4 GiB). A larger declared
        // minimum would make instantiation allocate past the address space —
        // reject it here rather than OOM/hang trying to zero-fill it.
        ? | < mn 0 > mn 65536 { ( __mod_err m `memory minimum exceeds wasm32 limit` ) = mn 0 } {}
        ? == k 0 { = . m has_mem 1 = . m mem_min mn = . m mem_max mx = . m mem_shared shared } {}
        = k + k 1
    }
}

// Data section: active segments (flag 0/2) carry an i32.const offset expr then
// raw bytes; passive segments (flag 1) carry bytes only (memory.init source).
@ __decode_data_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad data count` )
    : ~ i k 0
    ~ < k n {
        : i flag ( wc_u32 c )
        ? | < flag 0 > flag 2 { ( __mod_err m `malformed data segment kind` ) } {}
        ? == flag 2 { ? != 0 ( wc_u32 c ) { ( __mod_err m `unknown memory` ) } {} } {}  // explicit memidx
        ? & != flag 1 == 0 . m has_mem { ( __mod_err m `unknown memory` ) } {}
        // An address is unsigned: past 2 GiB the i32 that spells it is negative.
        : i offset ? != flag 1 & ( __const_expr c m 127 ) 4294967295 0
        : i blen ( __chk_count c m ( wc_u32 c ) `bad data segment length` )
        ? ! . m ok { ^ v } {}
        // One memcpy for the payload. `__chk_count` has already bounded
        // blen by the bytes that remain, so the source range is in-bounds;
        // a push per byte cost nurlc.wasm 110 000 of them.
        : ( Vec u ) bytes ( slice_to_vec [u] ( slice_window [u] . c data . c pos blen ) )
        ( wc_skip c blen )
        // An active segment is copied into the INITIAL memory at
        // instantiation, so whether it fits is decidable right here: the
        // offset and the length are both in hand and the declared minimum
        // cannot shrink. The spec makes an overhanging segment an
        // instantiation failure; saying so at decode keeps it one clean
        // rejection instead of a half-built instance.
        ? == flag 1 {} {
            ? | < offset 0 > offset - * . m mem_min 65536 blen {
                ( __mod_err m `data segment does not fit in linear memory` )
            } {}
        }
        : i passive ? == flag 1 1 0
        ( vec_push [( Box DataSeg )] . m datas ( box_new [DataSeg] @ DataSeg { offset bytes passive } ) )
        = k + k 1
    }
}

// Import section: record imported FUNCTIONS (module + field name resolve to a
// host/WASI implementation at call time). A table / memory / global import is
// a hard decode error — this runtime has nothing to satisfy it with, and
// running anyway would silently corrupt the module's own state.
@ __decode_import_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad import count` )
    : ~ i k 0
    ~ < k n {
        : ( Vec u ) mnm ( __name c m `bad import module length` )
        : ( Vec u ) fld ( __name c m `bad import field length` )
        : i kind ( wc_u8 c )
        ? == kind 0 {
            : i ti ( wc_u32 c )
            ? | < ti 0 >= ti ( vec_len [( Box FuncType )] . m types ) { ( __mod_err m `unknown type` ) } {}
            ( vec_push [( Box WImport )] . m imports ( box_new [WImport] @ WImport { mnm fld ti } ) )
            = . m num_import_funcs + . m num_import_funcs 1
        } {
            ( vec_free [u] mnm )
            ( vec_free [u] fld )
            ? . m ok {
                = . m ok F
                = . m err ( bytes_from_str ? == kind 1 `unsupported import: table` ? == kind 2 `unsupported import: memory` ? == kind 3 `unsupported import: global` `unsupported import kind` )
            } {}
            // consume the entry's immediates so the cursor stays coherent
            ? == kind 1 { ( wc_u8 c ) : i fl ( wc_u8 c ) ( wc_u32 c ) ? == fl 1 { ( wc_u32 c ) } {} } {
                ? == kind 2 { : i fl ( wc_u8 c ) ( wc_u32 c ) ? == fl 1 { ( wc_u32 c ) } {} } {
                    ? == kind 3 { ( wc_u8 c ) ( wc_u8 c ) } {} } }
        }
        = k + k 1
    }
}

// Global section: each global = valtype, mutability, const init expr.
@ __decode_global_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad global count` )
    : ~ i k 0
    ~ < k n {
        : i t ( __valtype c m )
        ( vec_push [i] . m global_type t )
        : i mut ( wc_u8 c )
        ? > mut 1 { ( __mod_err m `malformed mutability` ) } {}
        ( vec_push [i] . m global_init ( __const_expr c m t ) )
        ( vec_push [i] . m global_high . m const_hi )
        ? == t 123 { = . m vglobals 1 } {}
        ( vec_push [i] . m global_mut mut )
        = k + k 1
    }
}

// Table section: allocate the first table (size = min, slots null = −1),
// recording its declared maximum for table.grow. funcref and externref
// tables share the representation: entries are function indices or −1
// for null — and without the GC proposal a module can only ever put
// null (ref.null extern) into an externref table, so −1 covers it.
@ __decode_table_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad table count` )
    // One table is materialised; accepting more would let table-1 ops
    // silently operate on table 0 — reject instead of misexecute.
    ? > n 1 { ( __mod_err m `multiple tables unsupported` ) } {}
    : ~ i k 0
    ~ < k n {
        : i et ( wc_u8 c )  // elemtype: 0x70 funcref / 0x6f externref
        ? & != et 112 != et 111 { ( __mod_err m `unsupported table element type` ) } {}
        : i flag ( wc_u8 c )
        ? > flag 1 { ( __mod_err m `malformed limits flags` ) } {}
        : ~ i mn ( wc_u32 c )
        : i mx ? == flag 1 ( wc_u32 c ) -1
        ? & == flag 1 < mx mn { ( __mod_err m `size minimum must not be greater than maximum` ) } {}
        // A table's initial size is materialised as a null-filled image; cap it
        // to the same 10M-slot ceiling table.grow enforces so a bogus minimum
        // cannot exhaust memory at decode.
        ? | < mn 0 > mn 10000000 { ( __mod_err m `table minimum exceeds limit` ) = mn 0 } {}
        ? == k 0 {
            = . m has_table 1
            = . m table_max mx
            = . m table_type et
            : ~ i j 0
            ~ < j mn { ( vec_push [i] . m table -1 ) = j + j 1 }
        } {}
        = k + k 1
    }
}

// Element section, all MVP+reftype encodings (flags 0–7):
//   bit0 passive/declared (1) vs active (0); bit1 explicit tableidx (active)
//   or declared (passive); bit2 element EXPRS instead of func indices.
// Active segments are applied to the table image here and then count as
// dropped; passive ones are stored for table.init.
@ __decode_elem_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad element count` )
    : ~ i k 0
    ~ < k n {
        : i flag ( wc_u32 c )
        ? | < flag 0 > flag 7 { ( __mod_err m `malformed elements segment kind` ) } {}
        : i active ? == & flag 1 0 1 0
        : ~ i off 0
        ? == active 1 {
            ? == & flag 2 2 { ? != 0 ( wc_u32 c ) { ( __mod_err m `element segment targets a nonzero table` ) } {} } {}  // explicit table index
            ? == 0 . m has_table { ( __mod_err m `unknown table` ) } {}
            = off ( __const_expr c m 127 )
        } {}
        // elemkind / reftype byte is present unless flag is 0 or 4
        : i kind ? & != flag 0 != flag 4 ( wc_u8 c ) 0
        : i rtype ? & > flag 4 == kind 111 111 112
        ? & & != flag 0 < flag 4 != kind 0 { ( __mod_err m `malformed element kind` ) } {}
        ? & > flag 4 ! ( mod_isref kind ) { ( __mod_err m `malformed reference type` ) } {}
        ? & & == active 1 != 0 . m has_table != rtype . m table_type { ( __mod_err m `type mismatch` ) } {}
        : i cnt ( __chk_count c m ( wc_u32 c ) `bad element entry count` )
        : ( Vec i ) funcs ( vec_with_cap [i] cnt )
        : ~ i j 0
        ~ < j cnt {
            ? >= flag 4 { ( vec_push [i] funcs ( __const_expr c m rtype ) ) } {
                : i fx ( wc_u32 c )
                ? | < fx 0 >= fx ( __nfuncs m ) { ( __mod_err m `unknown function` ) } {}
                ( vec_push [i] funcs fx )
            }
            = j + j 1
        }
        ? == active 1 {
            // The spec makes an overhanging active segment an instantiation
            // failure — the offset is a u32, so a negative canonical i32 is
            // far out of bounds, and even an EMPTY segment must trap when
            // its offset lies past the table end. Same shape as the data-
            // segment check: decidable here, rejected here.
            : i uoff & off 4294967295
            ? > + uoff cnt ( vec_len [i] . m table ) {
                ( __mod_err m `element segment does not fit its table` )
            } {
                : ~ i a 0
                ~ < a cnt {
                    ( vec_set [i] . m table + uoff a ?? ( vec_get [i] funcs a ) { T x → x F → -1 } )
                    = a + a 1
                }
            }
        } {}
        // active (and declared, flag 3/7) segments are dropped at instantiation
        : i passive ? | == flag 1 == flag 5 1 0
        ( vec_push [( Box ElemSeg )] . m elems ( box_new [ElemSeg] @ ElemSeg { funcs passive rtype } ) )
        = k + k 1
    }
}

// Code section: for each function, check its local declarations and record the
// [start,end) byte range of its instruction stream (ending at the final `end`).
// The declarations are runs, `count type`, so a few bytes can name very many
// locals: they are counted here, and written out only for a function that
// runs (_func_locals).
@ __decode_code_sec inout Wc c inout ModuleImpl m → v {
    : i n ( __chk_count c m ( wc_u32 c ) `bad code count` )
    = . m ncode n
    : ~ i k 0
    ~ < k n {
        : i bodysize ( __chk_count c m ( wc_u32 c ) `bad function body size` )
        : i body_end + . c pos bodysize
        : i decl . c pos
        : i ndecl ( __chk_count c m ( wc_u32 c ) `bad local-declaration count` )
        : ~ i nloc 0
        : ~ i d 0
        ~ < d ndecl {
            : i cnt ( wc_u32 c )
            ? < cnt 0 { ( __mod_err m `bad local run length` ) } { = nloc + nloc cnt }
            ( __valtype c m )
            ? > nloc 1000000 { ( __mod_err m `too many locals` ) = nloc 0 = d ndecl } {}
            = d + d 1
        }
        : i code_start . c pos
        : i typeidx ?? ( vec_get [i] . m functypes k ) { T x → x F → 0 }
        ( vec_push [( Box WFunc )] . m funcs ( box_new [WFunc] @ WFunc { typeidx nloc decl code_start body_end } ) )
        = . c pos body_end  // skip to next body
        = k + k 1
    }
}

// the types of a function's declared locals
@ _func_locals ModuleImpl m WFunc f → ( Vec i ) {
    : ( Vec i ) out ( vec_with_cap [i] . f nloc )
    : ~ Wc c ( wc_new . m code )
    = . c pos . f decl
    : i n ( wc_uleb c )
    : ~ i d 0
    ~ < d n {
        : i cnt ( wc_uleb c )
        : i ty ( wc_u8 c )
        : ~ i j 0
        ~ < j cnt { ( vec_push [i] out ty ) = j + j 1 }
        = d + d 1
    }
    ^ out
}

// Custom section: if it is the "name" section, harvest subsection 1
// (function names) for diagnostics; anything else is skipped.
@ __decode_custom_sec inout Wc c inout ModuleImpl m i sec_end → v {
    : ( Vec u ) id ( __name c m `bad custom section name length` )
    ? | | . c bad ! . m ok ! ( __name_eq id `name` ) { = . c pos sec_end ^ v } {}
    ~ < . c pos sec_end {
        : i sub ( wc_u8 c )
        : i ssize ( wc_u32 c )
        // A negative (overlong-LEB) or over-long subsection size would drive
        // sub_end before pos and spin this loop; abandon the name section then.
        ? | < ssize 0 > ssize ( wc_avail c ) { = . c pos sec_end } {
            : i sub_end + . c pos ssize
            ? == sub 1 {  // function names: count, then (funcidx, name) pairs
                : i n ( __chk_count c m ( wc_u32 c ) `bad name count` )
                : ~ i k 0
                ~ < k n {
                    : i fi ( wc_u32 c )
                    : i ln ( __chk_count c m ( wc_u32 c ) `bad name length` )
                    : ( Vec u ) nm ( vec_with_cap [u] ln )
                    : ~ i a 0
                    ~ < a ln { ( vec_push [u] nm ( wc_u8 c ) ) = a + a 1 }
                    ( vec_push [i] . m name_idx fi )
                    ( vec_push [( Box NameBuf )] . m name_str ( box_new [NameBuf] @ NameBuf { nm } ) )
                    = k + k 1
                }
            } {}
            = . c pos sub_end }
    }
    // names that make no sense are no names: the module is as good without
    ? ! . m ok { = . m ok T = . m err ( vec_new [u] ) } {}
    = . c bad F
    = . c pos sec_end
}

// The name-section name of function `fidx` as a fresh byte vector (empty if
// unknown). Cold path — linear scan is fine (used only for trap backtraces).
@ _module_func_name ModuleImpl m i fidx → ( Vec u ) {
    : i n ( vec_len [i] . m name_idx )
    : ~ i k 0
    ~ < k n {
        ? == ?? ( vec_get [i] . m name_idx k ) { T x → x F → -1 } fidx {
            ?? ( vec_get [( Box NameBuf )] . m name_str k ) {
                T bx → {
                    : NameBuf nb ( box_get [NameBuf] bx )
                    : ( Vec u ) out ( vec_with_cap [u] ( vec_len [u] . nb bytes ) )
                    : i bn ( vec_len [u] . nb bytes )
                    : ~ i b 0
                    ~ < b bn { ( vec_push [u] out ?? ( vec_get [u] . nb bytes b ) { T x → x F → # u 0 } ) = b + b 1 }
                    ^ out
                }
                F → {}
            }
        } {}
        = k + k 1
    }
    ^ ( vec_new [u] )
}

@ module_func_name Module m__h i fidx → ( Vec u ) { ^ ( _module_func_name ( module_impl m__h ) fidx ) }

// Decode a whole module. On error, module_ok is F and module_err says why.
// The module takes over `bytes` as its image (functions index into it).
@ module_decode sink ( Vec u ) bytes → Module {
    : ~ ModuleImpl m @ ModuleImpl {
        ( vec_new [( Box FuncType )] ) ( vec_new [i] ) ( vec_new [( Box WFunc )] ) ( vec_new [( Box WExport )] )
        ( vec_new [u] ) 0 0 0 0 ( vec_new [( Box DataSeg )] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        0 ( vec_new [i] ) 0 0 ( vec_new [( Box ElemSeg )] ) ( vec_new [( Box WImport )] ) 0 -1 ( vec_new [i] ) 0 0 0 0 -1
        ( vec_new [i] ) ( vec_new [( Box NameBuf )] ) T ( vec_new [u] )
    }
    // The image stays out of `m` while it is read (the cursor borrows it)
    // and becomes the module's code when the decode is done.
    ( __mod_decode_into m bytes )
    ^ @ Module { ( arc_new [ModuleImpl] m ) }
}

@ __mod_decode_into inout ModuleImpl m sink ( Vec u ) img → v {
    ( __mod_decode_sections m img )
    = . m code img
}

@ __mod_decode_sections inout ModuleImpl m ( Vec u ) img → v {
    : ~ Wc c ( wc_new img )
    // header: 00 61 73 6d 01 00 00 00
    ? < . c len 8 { ( __mod_err m `not a wasm module` ) ^ } {}
    ? ! & == ( wc_u8 c ) 0 & == ( wc_u8 c ) 97 & == ( wc_u8 c ) 115 == ( wc_u8 c ) 109 {
        ( __mod_err m `bad wasm magic` ) ^
    } {}
    ? ! & & == ( wc_u8 c ) 1 == ( wc_u8 c ) 0 & == ( wc_u8 c ) 0 == ( wc_u8 c ) 0 { ( __mod_err m `unknown binary version` ) ^ } {}
    : i all . c len
    : ~ i last 0  // the order of the section before
    ~ & . m ok ! ( wc_eof c ) {
        : i id ( wc_u8 c )
        : i size ( wc_u32 c )
        // A section can be no larger than the input that remains, and never
        // negative. An over-long LEB (10 bytes, high bit set) decodes to a
        // negative i64; without the `< size 0` guard `pos + size` lands before
        // pos and the outer loop re-decodes earlier bytes forever.
        ? | | < size 0 > size ( wc_avail c ) > . c pos all { ( __mod_err m `bad section size` ) ^ } {}
        : i sec_end + . c pos size
        // each section once, in the order of the ids; the data count's place
        // is in front of the code
        : i rank ? == id 12 19 * id 2
        ? > id 12 { ( __mod_err m `malformed section id` ) ^ } {}
        ? != id 0 { ? <= rank last { ( __mod_err m `unexpected content after last section` ) ^ } {} = last rank } {}
        = . c len sec_end
        ? == id 0 { ( __decode_custom_sec c m sec_end ) } {}
        ? == id 1 { ( __decode_type_sec c m ) } {}
        ? == id 2 { ( __decode_import_sec c m ) } {}
        ? == id 3 { ( __decode_func_sec c m ) } {}
        ? == id 4 { ( __decode_table_sec c m ) } {}
        ? == id 5 { ( __decode_mem_sec c m ) } {}
        ? == id 6 { ( __decode_global_sec c m ) } {}
        ? == id 7 { ( __decode_export_sec c m ) } {}
        ? == id 8 { ( __decode_start_sec c m ) } {}
        ? == id 9 { ( __decode_elem_sec c m ) } {}
        ? == id 10 { ( __decode_code_sec c m ) } {}
        ? == id 11 { ( __decode_data_sec c m ) } {}
        ? == id 12 { = . m ndata ( wc_u32 c ) } {}
        ? . c bad { ( __mod_err m `malformed integer` ) } {}
        ? != . c pos sec_end { ( __mod_err m `section size mismatch` ) } {}
        = . c pos sec_end
        = . c len all
    }
    ? != . m ncode ( vec_len [i] . m functypes ) { ( __mod_err m `function and code section have inconsistent lengths` ) } {}
    ? & >= . m ndata 0 != . m ndata ( vec_len [( Box DataSeg )] . m datas ) { ( __mod_err m `data count and data section have inconsistent lengths` ) } {}
}

// Find an exported GLOBAL's index by name (-1 if absent). wasi-threads
// needs one: `__stack_pointer` is what gives a spawned thread its own
// stack, and only the host can set it before the thread's first call.
@ _module_export_global ModuleImpl m s name → i {
    : i n ( vec_len [( Box WExport )] . m exports )
    : ~ i found -1
    : ~ i k 0
    ~ & == found -1 < k n {
        ?? ( vec_get [( Box WExport )] . m exports k ) {
            T bx → {
                : WExport x ( box_get [WExport] bx )
                ? & == . x kind 3 ( __name_eq . x name name ) { = found . x index } {}
            }
            F → {}
        }
        = k + k 1
    }
    ^ found
}

@ module_export_global Module m__h s name → i { ^ ( _module_export_global ( module_impl m__h ) name ) }

// Find an exported function index by name (-1 if absent).
@ _module_export_func ModuleImpl m s name → i {
    : i n ( vec_len [( Box WExport )] . m exports )
    : ~ i found -1
    : ~ i k 0
    ~ & == found -1 < k n {
        ?? ( vec_get [( Box WExport )] . m exports k ) {
            T bx → {
                : WExport x ( box_get [WExport] bx )
                ? & == . x kind 0 ( __name_eq . x name name ) { = found . x index } {}
            }
            F → {}
        }
        = k + k 1
    }
    ^ found
}

@ module_export_func Module m__h s name → i { ^ ( _module_export_func ( module_impl m__h ) name ) }

// The index of the type of any function, imported (low indices) or defined;
// -1 when there is no such function.
// (`inout` only so the record is passed by address: it is read, never
// written, and on the import-call path a by-value copy of it per call
// showed up as 2 % of the instructions.)
@ _module_func_typeidx inout ModuleImpl m i fidx → i {
    ? < fidx 0 { ^ -1 } {}
    ? < fidx . m num_import_funcs {
        ^ ?? ( vec_get [( Box WImport )] . m imports fidx ) { T x → . ( box_get [WImport] x ) typeidx F → -1 }
    } {}
    ^ ?? ( vec_get [( Box WFunc )] . m funcs - fidx . m num_import_funcs ) { T x → . ( box_get [WFunc] x ) typeidx F → -1 }
}

// The type of function `fidx` (imported or defined), copied out of the
// module — what a caller outside the interpreter (the CLI parsing its
// arguments) reads; F when the index is out of range.
@ module_func_sig Module m__h i fidx → ?FuncType { ^ ( __module_func_sig ( module_impl m__h ) fidx ) }

@ __module_func_sig ModuleImpl m i fidx → ?FuncType {
    ? < fidx 0 { ^ @ ?FuncType { F } } {}
    : ~ i ti -1
    ? < fidx . m num_import_funcs {
        ?? ( vec_get [( Box WImport )] . m imports fidx ) { T x → { = ti . ( box_get [WImport] x ) typeidx } F → {} }
    } {
        ?? ( vec_get [( Box WFunc )] . m funcs - fidx . m num_import_funcs ) { T x → { = ti . ( box_get [WFunc] x ) typeidx } F → {} }
    }
    ?? ( vec_get [( Box FuncType )] . m types ti ) {
        T x → {
            : FuncType ft ( box_get [FuncType] x )
            ^ @ ?FuncType { T @ FuncType { ( vec_clone [i] . ft params ) ( vec_clone [i] . ft results ) } }
        }
        F → {}
    }
    ^ @ ?FuncType { F }
}

// Structural function-type equality (the call_indirect runtime check): same
// parameter and result valtypes, in order.
@ functype_eq FuncType a FuncType b → b {
    : i np ( vec_len [i] . a params )
    ? != np ( vec_len [i] . b params ) { ^ F } {}
    : i nr ( vec_len [i] . a results )
    ? != nr ( vec_len [i] . b results ) { ^ F } {}
    : ~ b eq T
    : ~ i k 0
    ~ & eq < k np {
        ? != ?? ( vec_get [i] . a params k ) { T x → x F → -1 } ?? ( vec_get [i] . b params k ) { T x → x F → -2 } { = eq F } {}
        = k + k 1
    }
    = k 0
    ~ & eq < k nr {
        ? != ?? ( vec_get [i] . a results k ) { T x → x F → -1 } ?? ( vec_get [i] . b results k ) { T x → x F → -2 } { = eq F } {}
        = k + k 1
    }
    ^ eq
}

@ __name_eq ( Vec u ) nm s want → b {
    : ( Slice u ) want_v ( slice_of_str want )
    : i n ( vec_len [u] nm )
    ? != n ( nurl_str_len want ) { ^ F } {}
    : ~ b eq T : ~ i k 0
    ~ & eq < k n {
        : i a ?? ( vec_get [u] nm k ) { T x → # i x F → -1 }
        ? != a ( slice_byte want_v k ) { = eq F } {}
        = k + k 1
    }
    ^ eq
}
