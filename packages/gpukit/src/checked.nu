// gpukit/checked.nu — kernels a safe caller may write.
//
// gk_run hands a kernel's source to the device compiler as is: a kernel
// can index any address it is given, so only `unsafe` code may launch
// one. A CHECKED kernel is written in a subset that cannot: its body
// reaches memory only through
//
//     LD(name, i)        the element at i of buffer `name` (its last
//                        element when i is outside it)
//     ST(name, i, v)     store v there (nothing past its end; outputs only)
//
// which gpukit defines per buffer from that buffer's own length, so every
// access is checked against the memory the call bound. The body sees its
// scalars by name, `gid` (this thread's index) and `nthreads` (how many
// run; a thread past it returns before the body). It may declare scalar
// locals, branch, loop and call the math functions below — nothing that
// makes or follows an address:
//
//   • no pointer declaration or dereference: a `*` that is not between
//     two operands, a `&` that takes an address, `[` `]`, `.`/`->`
//     (number literals aside), `#`, quotes and backslashes;
//   • no name gpukit keeps for itself (anything starting with `__`, bar
//     the rounding intrinsics), no `asm`, `goto`, `typedef`, `struct`,
//     casts by keyword, `new` or `delete`;
//   • calls only to LD / ST and a fixed list of math functions;
//   • braces and parentheses that balance, so the body cannot close the
//     kernel and write code after it.
//
// gk_run_checked rejects a body outside the subset (F, and the reason in
// gk_checked_error) before anything is compiled. What remains is a kernel
// that cannot reach memory it was not given, so launching one is safe.
//
//   : ~ GkCall c ( gk_call_new )
//   ( gk_call_in_f c `x` xs )         // moved in; ( gk_call_take_f c `y` ) moves out
//   ( gk_call_out_f c `y` ( vec_zeroed [f] n ) )
//   ( gk_call_i64 c `n` n )
//   : b ok ( gk_run_checked kit c `scale2` `ST(y, gid, 2.0 * LD(x, gid));` n 256 )
//   : ( Vec f ) ys ( gk_call_take_f c `y` )

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/bytes.nu`
$ `gpukit.nu`
$ `devbuf.nu`

// One binding: kind 0 f64 input, 1 f64 output, 2 i64 input, 3 i64 output,
// 4 i64 scalar, 5 f64 scalar, 6 f64 input view, 7 i64 input view, 8 device
// buffer read, 9 device buffer read and written, 10 f64 output view, 11 i64
// output view, 12 16-bit float device buffer read (as floats), 13 byte
// buffer read, 14 read and written, 15 bytes in pieces read (the buffer is
// their table). `slot` indexes fv / iv for a buffer and holds
// the value (an f64's bits) for a scalar.
: GkCall {
    ( Vec String ) names
    ( Vec i ) kinds
    ( Vec i ) slots
    ( Vec ( Vec f ) ) fv
    ( Vec ( Vec i ) ) iv
    ( Vec ( Slice f ) ) fs  // inputs bound as views: read where they are
    ( Vec ( Slice i ) ) is
    ( Vec ( Slice f ) ) ofs  // outputs bound as views, apart from what is only read
    ( Vec ( Slice i ) ) ois
    ( Vec GkBuf ) db  // device buffers (gk_call_dev / _dev_in): used where they live
    ( Vec GkHBuf ) hb  // 16-bit float buffers (gk_call_half_in): read where they live
    ( Vec GkBBuf ) qb  // byte buffers (gk_call_bytes_in): read where they live
    String err  // why gk_run_checked refused the kernel ("" when it did not)
    b exact  // gk_call_exact: the kernel is built for the buffers' lengths
}

// (the binding lists sized for a dozen at the start: a call is built on
// every launch, and growing them one push at a time was most of what a
// small kernel's launch cost on the host)
@ gk_call_new → GkCall {
    ^ @ GkCall { ( vec_with_cap [String] 12 ) ( vec_with_cap [i] 12 ) ( vec_with_cap [i] 12 ) ( vec_new [( Vec f )] ) ( vec_new [( Vec i )] ) ( vec_new [( Slice f )] ) ( vec_new [( Slice i )] ) ( vec_new [( Slice f )] ) ( vec_new [( Slice i )] ) ( vec_with_cap [GkBuf] 6 ) ( vec_new [GkHBuf] ) ( vec_new [GkBBuf] ) ( string_new ) F }
}

// (A cache key is the bindings' names and kinds side by side, and two
// lists of bindings give one key only if a name could hold a kind or a
// separator. A name that is not an identifier is kept with a `#` in
// front: no kernel is ever built for it, so its key never finds one built
// for other bindings.)
@ __gkc_add inout GkCall c s name i kind i slot → v {
    ? ( __gkc_ident name ) { ( vec_push [String] . c names ( string_from name ) ) } {
        : ~ String bad ( string_from `#` )
        ( string_push_str bad name )
        ( vec_push [String] . c names bad )
    }
    ( vec_push [i] . c kinds kind )
    ( vec_push [i] . c slots slot )
}

@ gk_call_in_f inout GkCall c s name sink ( Vec f ) v → v {
    ( __gkc_add c name 0 ( vec_len [( Vec f )] . c fv ) )
    ( vec_push [( Vec f )] . c fv v )
}

@ gk_call_out_f inout GkCall c s name sink ( Vec f ) v → v {
    ( __gkc_add c name 1 ( vec_len [( Vec f )] . c fv ) )
    ( vec_push [( Vec f )] . c fv v )
}

@ gk_call_in_i inout GkCall c s name sink ( Vec i ) v → v {
    ( __gkc_add c name 2 ( vec_len [( Vec i )] . c iv ) )
    ( vec_push [( Vec i )] . c iv v )
}

@ gk_call_out_i inout GkCall c s name sink ( Vec i ) v → v {
    ( __gkc_add c name 3 ( vec_len [( Vec i )] . c iv ) )
    ( vec_push [( Vec i )] . c iv v )
}

// An input read where it is — a view of the caller's data, no copy; the
// borrow checker keeps what it views alive while the call holds it.
@ gk_call_view_f inout GkCall c s name ( Slice f ) v → v {
    ( __gkc_add c name 6 ( vec_len [( Slice f )] . c fs ) )
    ( vec_push [( Slice f )] . c fs v )
}

// An output read and written where it is — a view of the caller's storage
// (a Slice is writable, as slice_put is): the kernel's stores land in it,
// and an element the kernel does not write keeps its value.
@ gk_call_view_out_f inout GkCall c s name ( Slice f ) v → v {
    ( __gkc_add c name 10 ( vec_len [( Slice f )] . c ofs ) )
    ( vec_push [( Slice f )] . c ofs v )
}

@ gk_call_view_out_i inout GkCall c s name ( Slice i ) v → v {
    ( __gkc_add c name 11 ( vec_len [( Slice i )] . c ois ) )
    ( vec_push [( Slice i )] . c ois v )
}

@ gk_call_view_i inout GkCall c s name ( Slice i ) v → v {
    ( __gkc_add c name 7 ( vec_len [( Slice i )] . c is ) )
    ( vec_push [( Slice i )] . c is v )
}

@ gk_call_i64 inout GkCall c s name i x → v { ( __gkc_add c name 4 x ) }

@ gk_call_f64 inout GkCall c s name f x → v { ( __gkc_add c name 5 ( f64_to_bits x ) ) }

// A device buffer the kernel reads (gk_run_checked_dev): nothing is copied;
// the call holds another owner of the buffer's block while it holds the
// binding, and the caller keeps its own.
@ gk_call_dev_in inout GkCall c s name GkBuf b → v {
    ( __gkc_add c name 8 ( vec_len [GkBuf] . c db ) )
    ( vec_push [GkBuf] . c db ( gk_buf_view b 0 . b n ) )
}

// A buffer of 16-bit floats (f16 or bf16) the kernel reads: LD(name, i)
// is the element as a float, converted exactly. Read only. (The call holds
// another owner of the buffer; the caller keeps its own.)
@ gk_call_half_in inout GkCall c s name GkHBuf h → v {
    ( __gkc_add c name 12 ( vec_len [GkHBuf] . c hb ) )
    ( vec_push [GkHBuf] . c hb ( _gk_hbuf_share h ) )
}

// A byte buffer the kernel reads (gk_run_checked_dev): LD gives a byte,
// LD16 / LD32 the aligned word holding it (see GkBBuf).
@ gk_call_bytes_in inout GkCall c s name GkBBuf q → v {
    ( __gkc_add c name 13 ( vec_len [GkBBuf] . c qb ) )
    ( vec_push [GkBBuf] . c qb ( _gk_bbuf_share q ) )
}

// Bytes that lie in pieces (dev.nu: GkPieces) the kernel reads: LD32 gives the
// aligned word holding byte i, LD16 and LD a part of it, byte i being
// gk_pieces_at's; 0 where there is no piece. No windows, and a launch with
// them writes to no page-locked memory (gk_pinned_buf): it could be theirs.
@ gk_call_pieces_in inout GkCall c s name GkPieces t → v {
    ( __gkc_add c name 15 ( vec_len [GkBBuf] . c qb ) )
    ( vec_push [GkBBuf] . c qb ( _gk_pieces_tab t ) )
}

// A byte buffer the kernel reads and writes: as gk_call_bytes_in, and
// ST(name, i, v) stores the low byte of v at byte i (a store out of range
// is dropped). (A table of addresses is none to write: it is bound as no
// buffer, and the launch refused.)
@ gk_call_bytes inout GkCall c s name GkBBuf q → v {
    ( __gkc_add c name 14 ( vec_len [GkBBuf] . c qb ) )
    ( vec_push [GkBBuf] . c qb ? . q tab ( gk_bbuf_none ) ( _gk_bbuf_share q ) )
}

// A device buffer the kernel reads and writes.
@ gk_call_dev inout GkCall c s name GkBuf b → v {
    ( __gkc_add c name 9 ( vec_len [GkBuf] . c db ) )
    ( vec_push [GkBuf] . c db ( gk_buf_view b 0 . b n ) )
}

// Build the kernel for its device buffers' lengths (gk_run_checked_dev):
// each is a constant in the kernel's source and part of the key it is
// cached under — buffers of other lengths build another kernel. For a
// kernel whose dimensions are constants too (one compiled per shape):
// then a window, or a load whose index the loops bound, is seen to be in
// range at compile time, and its check folds away.
@ gk_call_exact inout GkCall c → v { = . c exact T }

// Give scalar `name` a new value — one call launched again and again. F
// when the call has no such scalar.
@ gk_call_set_i64 inout GkCall c s name i x → b {
    : i k ( __gkc_find c name )
    ? | < k 0 != ( vec_at [i] . c kinds k ) 4 { ^ F } {}
    ^ ( vec_set [i] . c slots k x )
}

@ gk_call_set_f64 inout GkCall c s name f x → b {
    : i k ( __gkc_find c name )
    ? | < k 0 != ( vec_at [i] . c kinds k ) 5 { ^ F } {}
    ^ ( vec_set [i] . c slots k ( f64_to_bits x ) )
}

@ __gkc_find GkCall c s name → i {
    : i n ( vec_len [String] . c names )
    : ~ i k 0
    ~ < k n {
        ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . c names k ) ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Move buffer `name` back out of the call (an empty Vec when there is none).
@ gk_call_take_f inout GkCall c s name → ( Vec f ) {
    : i k ( __gkc_find c name )
    ? | < k 0 > ( vec_at [i] . c kinds k ) 1 { ^ ( vec_new [f] ) } {}
    ?? ( vec_replace [( Vec f )] . c fv ( vec_at [i] . c slots k ) ( vec_new [f] ) ) {
        T v → { ^ v }
        F → { ^ ( vec_new [f] ) }
    }
}

@ gk_call_take_i inout GkCall c s name → ( Vec i ) {
    : i k ( __gkc_find c name )
    ? | < k 0 | < ( vec_at [i] . c kinds k ) 2 > ( vec_at [i] . c kinds k ) 3 { ^ ( vec_new [i] ) } {}
    ?? ( vec_replace [( Vec i )] . c iv ( vec_at [i] . c slots k ) ( vec_new [i] ) ) {
        T v → { ^ v }
        F → { ^ ( vec_new [i] ) }
    }
}

@ __gkc_eq s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// Is `w` one of the space-separated words of `list`?
@ __gkc_word_in s list s w → b {
    : ( Slice u ) lv ( slice_of_str list )
    : ( Slice u ) wv ( slice_of_str w )
    : i n ( slice_len [u] lv )
    : i m ( slice_len [u] wv )
    ? == m 0 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ~ & < k n == ( slice_byte lv k ) 32 { = k + k 1 }
        : i s0 k
        ~ & < k n != ( slice_byte lv k ) 32 { = k + k 1 }
        ? == - k s0 m {
            : ~ b same T
            : ~ i j 0
            ~ & same < j m { ? != ( slice_byte lv + s0 j ) ( slice_byte wv j ) { = same F } {} = j + j 1 }
            ? same { ^ T } {}
        } {}
    }
    ^ F
}

@ __gkc_char i c → String {
    : ~ String o ( string_new )
    ( string_push_char o c )
    ^ o
}

@ __gkc_sub ( Slice u ) b i s0 i e → String {
    : ~ String o ( string_new )
    : ~ i k s0
    ~ < k e { ( string_push_char o ( slice_byte b k ) ) = k + k 1 }
    ^ o
}

// Kernels checked and built before: key (name, bindings, body) → the
// built source and its entry point, shared (an Arc) so a launch reads them
// in place. A fit launches the same kernel every round; checking its body
// once is enough.
// `raw`, as the cache is: `src` is a kernel `ename` built from a body that
// __gkc_check has passed for the bindings `key` holds, and a launch over such
// bindings takes it at its word.
raw : GkcBuilt { String key String src String ename b shfl }  // shfl: the blocks must be whole warps

raw : GkcCache {
    ( Vec String ) keys
    ( Vec ( Arc GkcBuilt ) ) built
    ( Vec String ) names  // each entry's kernel entry point
    ( HashMap String i ) ix  // key → entry
}

// SAFETY: no entries.
unsafe @ __gkc_cache0 → ( Locked GkcCache ) { ^ ( locked_new [GkcCache] @ GkcCache { ( vec_new [String] ) ( vec_new [( Arc GkcBuilt )] ) ( vec_new [String] ) ( map_new [String i] ) } ) }

: ( Locked GkcCache ) g_gkc_cache ( __gkc_cache0 )

// SAFETY: an empty source: nothing is launched for it.
unsafe @ __gkc_none → ( Arc GkcBuilt ) { ^ ( arc_new [GkcBuilt] @ GkcBuilt { ( string_new ) ( string_new ) ( string_new ) F } ) }

@ __gkc_hash s x → i { ^ ( hash_string x ) }

@ __gkc_keq String a s b → b { ^ ( eq_string ( string_data a ) b ) }

// The cache entry of `key` (-1 when there is none), and what it built
// (an empty source while its build is still to come).
@ __gkc_lookup s key inout i idx → ( Arc GkcBuilt ) {
    : ~ GkcCache c ( locked_take [GkcCache] g_gkc_cache )
    = idx ?? ( map_get_with [String i s] . c ix key \ s x → i { ^ ( __gkc_hash x ) } \ String a s b → b { ^ ( __gkc_keq a b ) } ) { T v → v F → -1 }
    ? >= idx 0 {
        : ( Arc GkcBuilt ) r ( arc_clone [GkcBuilt] ( vec_at [( Arc GkcBuilt )] . c built idx ) )
        ( locked_restore [GkcCache] g_gkc_cache c )
        ^ r
    } {}
    ( locked_restore [GkcCache] g_gkc_cache c )
    ^ ( __gkc_none )
}

// A new entry at the end of the cache, with nothing built yet.
// SAFETY: an empty source is launched for no key.
unsafe @ __gkc_cache_add inout GkcCache c sink String key sink String name → v {
    : i idx ( vec_len [String] . c keys )
    ( vec_push [String] . c keys ( string_clone key ) )
    ( vec_push [( Arc GkcBuilt )] . c built ( __gkc_none ) )
    ( vec_push [String] . c names name )
    : ?i _o ( map_set [String i] . c ix key idx \ String x → i { ^ ( __gkc_hash ( string_data x ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
}

// A cache entry for `key`, its source to come. Its entry point is
// `kname__gk<16 hex digits of the key's BLAKE3>`: the same in every
// process, so a static build — whose kernels a census recorded in another
// process — links the name this process asks for (an index in first-use
// order made the names depend on what ran first). Two keys never share a
// name: should two hash alike, the later one's name takes its index too.
@ __gkc_reserve s key s kname → i {
    : ( Vec u ) kb ( bytes_from_str key )
    : String hx ( blake3_hex kb )
    : ~ String nm ( string_from kname )
    ( string_push_str nm `__gk` ) ( string_push_str nm ( string_data ( string_substr hx 0 16 ) ) )
    : ~ GkcCache c ( locked_take [GkcCache] g_gkc_cache )
    : i idx ( vec_len [String] . c keys )
    : ~ b taken F
    : ~ i k 0
    ~ < k idx { ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . c names k ) ) ( string_data nm ) ) { = taken T } {} = k + k 1 }
    ? taken { ( string_push_char nm 95 ) ( string_push_int nm idx ) } {}
    ( __gkc_cache_add c ( string_from key ) nm )
    ( locked_restore [GkcCache] g_gkc_cache c )
    ^ idx
}

// Entry `idx` built `a`, handed back.
// SAFETY: a GkcBuilt goes under its own key and no other.
unsafe @ __gkc_store i idx ( Arc GkcBuilt ) a → ( Arc GkcBuilt ) {
    : ~ GkcCache c ( locked_take [GkcCache] g_gkc_cache )
    : b mine ( eq_string ( string_data ( vec_at [String] . c keys idx ) ) ( string_data . ( arc_get [GkcBuilt] a ) key ) )
    ? mine { : b _ok ( vec_set [( Arc GkcBuilt )] . c built idx ( arc_clone [GkcBuilt] a ) ) } {}
    ( locked_restore [GkcCache] g_gkc_cache c )
    ^ ? mine ( arc_clone [GkcBuilt] a ) ( __gkc_none )
}

// What a check has just built, to be kept: the kernel `ename` in `src` for the
// bindings in `key`, cache entry `idx` (an empty source: nothing).
: GkcMade { i idx String key String src String ename b shfl }

@ __gkc_unmade → GkcMade { ^ @ GkcMade { -1 ( string_new ) ( string_new ) ( string_new ) F } }

// The entry point of cache entry `idx`.
@ __gkc_entry i idx → String {
    : GkcCache c ( locked_take [GkcCache] g_gkc_cache )
    : String e ( string_from ( string_data ( vec_at [String] . c names idx ) ) )
    ( locked_restore [GkcCache] g_gkc_cache c )
    ^ e
}

// ── The subset ────────────────────────────────────────────────────────

// Why the last gk_run_checked over `c` refused its kernel ("" when it did not).
@ gk_checked_error GkCall c → s { ^ ( string_data . c err ) }

@ __gkc_alpha i c → b { ^ | | & >= c 97 <= c 122 & >= c 65 <= c 90 == c 95 }

@ __gkc_digit i c → b { ^ & >= c 48 <= c 57 }

// A letter or `_`, then letters, digits and `_`.
@ __gkc_ident s w → b {
    : ( Slice u ) wv ( slice_of_str w )
    : i n ( slice_len [u] wv )
    ? == n 0 { ^ F } {}
    ? ( __gkc_alpha ( slice_byte wv 0 ) ) {} { ^ F }
    : ~ i k 1
    ~ < k n { ? | ( __gkc_alpha ( slice_byte wv k ) ) ( __gkc_digit ( slice_byte wv k ) ) {} { ^ F } = k + k 1 }
    ^ T
}

// The math a body may call.
@ __gkc_callable s w → b {
    ? ( __gkc_word_in `LD ST if for while switch return sizeof min max abs fabs fabsf sqrt sqrtf rsqrt rsqrtf exp expf exp2 exp2f expm1 log logf log2 log2f log1p log1pf log10 log10f sin sinf cos cosf tan tanf tanh tanhf sinh cosh atan atanf atan2 atan2f asin asinf acos acosf pow powf fmin fminf fmax fmaxf floor floorf ceil ceilf round roundf trunc truncf fmod fmodf erf erff erfc erfcf isnan isinf isfinite copysign copysignf __dadd_rn __dsub_rn __dmul_rn __ddiv_rn __fadd_rn __fsub_rn __fmul_rn __fdiv_rn __fsqrt_rn __dsqrt_rn SYNC SHARED_D SHARED_F SHARED_L SHFL_DOWN SHFL_XOR MMA16816 IMMA16832 IMMA16816 HPACK2 DP4A PERM LOCAL_D LOCAL_F LOCAL_L LD16 LD32 LD4 LDV4 LDQ F16 BF16 FKEY WIN WINS LEN WIN2 LD2 ST2 ROWS COLS WIN3 LD3 ST3 PLANES AS_FLOAT AS_UINT CLZ POPC FN` w ) { ^ T } {}
    ^ ( __gkc_type w )
}

@ __gkc_type s w → b {
    ^ ( __gkc_word_in `float double int long short char unsigned signed bool void auto const size_t vec2 vec3 vec4` w )
}

// The functions of the vector types. A binding may have such a name (`length`,
// say): the kernel then has no such function.
@ __gkc_vecfn s w → b { ^ ( __gkc_word_in `dot cross length normalize mix clamp reflect` w ) }

// Names a body may not use at all. (The launch's own coordinates are given as
// `tid`, `bid` and `gid`, whose names the rule for SYNC() knows.)
@ __gkc_banned s w → b {
    ? ( __gkc_word_in `asm goto typedef struct union class template typename new delete operator this extern static register namespace using reinterpret_cast const_cast static_cast dynamic_cast decltype alignas volatile nullptr NULL blockIdx threadIdx blockDim gridDim` w ) { ^ T } {}
    // gpukit's own names, and every reserved one, bar the intrinsics
    : ( Slice u ) wv ( slice_of_str w )
    ? & >= ( slice_len [u] wv ) 2 & == ( slice_byte wv 0 ) 95 == ( slice_byte wv 1 ) 95 {
        ^ ! ( __gkc_word_in `__dadd_rn __dsub_rn __dmul_rn __ddiv_rn __fadd_rn __fsub_rn __fmul_rn __fdiv_rn __fsqrt_rn __dsqrt_rn` w )
    } {}
    ^ F
}

// The reason a body is refused, `at` the offending name or character.
@ __gkc_why s why s at → String {
    : ~ String o ( string_from why )
    ? != 0 ( nurl_str_len at ) { ( string_push_str o `: ` ) ( string_push_str o at ) } {}
    ^ o
}

// What __gkc_check asks to have written into a body, `4 · offset + kind`,
// ascending: kind 0 a value for a local declared without one; 1 the value a
// helper that runs on to its end gives back (in C++ that is undefined
// behaviour, not just a stale number); 2 the end of a helper's declaration.
@ __gkc_ins_text i kind → s {
    ? == kind 0 { ^ ` = 0` } {}
    ? == kind 1 { ^ ` return {}; ` } {}
    ^ `;`
}

@ __gkc_with_inits s body ( Vec i ) inits → String {
    : ( Slice u ) b ( slice_of_str body )
    : i n ( slice_len [u] b )
    : ~ String o ( string_with_cap + n * 12 ( vec_len [i] inits ) )
    : ~ i at 0
    : ~ i q 0
    : i m ( vec_len [i] inits )
    ~ < q m {
        : i e ( vec_at [i] inits q )
        : i p / e 4
        ( string_push_window o b at - p at )
        ( string_push_str o ( __gkc_ins_text % e 4 ) )
        = at p
        = q + q 1
    }
    ( string_push_window o b at - n at )
    ^ o
}

// A helper's head: `FN(type, name, type name, ...)` and its `{`, read as far as
// the parameters.
: GkcFn {
    i next  // where the parameters start (the `)` when there are none)
    b novalue  // declared void
    String name
    String err  // "" when the head is one
}

@ __gkc_fn_bad s why s at → GkcFn { ^ @ GkcFn { 0 F ( string_new ) ( __gkc_why why at ) } }

@ __gkc_skip_ws ( Slice u ) b i from → i {
    : ~ i k from
    ~ & < k ( slice_len [u] b ) <= ( slice_byte b k ) 32 { = k + k 1 }
    ^ k
}

@ __gkc_word_end ( Slice u ) b i from → i {
    : ~ i k from
    ~ & < k ( slice_len [u] b ) | ( __gkc_alpha ( slice_byte b k ) ) ( __gkc_digit ( slice_byte b k ) ) { = k + k 1 }
    ^ k
}

// (`from`: behind the word FN. `taken`: the names a helper may not have.)
@ __gkc_fn_head ( Slice u ) b i from s taken → GkcFn {
    : s form `FN(type, name, type a, type b) { ... }`
    : i n ( slice_len [u] b )
    : ~ i k ( __gkc_skip_ws b from )
    ? & < k n == ( slice_byte b k ) 40 {} { ^ ( __gkc_fn_bad form `FN` ) }
    = k + k 1
    : ~ b novalue F
    : ~ i words 0
    ~ T {
        = k ( __gkc_skip_ws b k )
        : i e ( __gkc_word_end b k )
        : String w ( __gkc_sub b k e )
        ? & ( __gkc_type ( string_data w ) ) ! ( __gkc_word_in `auto const` ( string_data w ) ) {} { ^ ( __gkc_fn_bad `a helper gives back a number, a vector or void` ( string_data w ) ) }
        ? ( __gkc_eq ( string_data w ) `void` ) { = novalue T } {}
        = words + words 1
        = k ( __gkc_skip_ws b e )
        ? >= k n { ^ ( __gkc_fn_bad form `FN` ) } {}
        ? == ( slice_byte b k ) 44 { break } {}
    }
    ? & novalue > words 1 { ^ ( __gkc_fn_bad form `void` ) } {}
    = k ( __gkc_skip_ws b + k 1 )
    : i e2 ( __gkc_word_end b k )
    : String nm ( __gkc_sub b k e2 )
    : s ns ( string_data nm )
    ? & ( __gkc_name_ok ns ) ! ( __gkc_vecfn ns ) {} { ^ ( __gkc_fn_bad `helper name` ns ) }
    ? ( __gkc_word_in taken ns ) { ^ ( __gkc_fn_bad `a helper named like a binding, an array, a window or another helper` ns ) } {}
    = k ( __gkc_skip_ws b e2 )
    ? >= k n { ^ ( __gkc_fn_bad form ns ) } {}
    ? == ( slice_byte b k ) 44 { ^ @ GkcFn { + k 1 novalue nm ( string_new ) } } {}
    ? == ( slice_byte b k ) 41 { ^ @ GkcFn { k novalue nm ( string_new ) } } {}
    ^ ( __gkc_fn_bad form ns )
}

// Is `body` inside the subset? `bufs` lists the buffer names LD / ST may
// take (outputs also in `outs`, byte buffers — LD16 / LD32 — in `wbufs`,
// the f32 buffers LD4 may read in `f4bufs`, the byte buffers LDQ may in
// `qbufs`).
@ __gkc_check s body s bufs s outs s wbufs s f4bufs s qbufs s w2 s w3 inout ( Vec i ) inits → String {
    : ( Slice u ) b ( slice_of_str body )
    : i n ( slice_len [u] b )
    : ~ i k 0
    // what came before the current token: 0 start/operator, 1 operand
    // (a name, a number, `)`), 2 a type name
    : ~ i prev 0
    : ~ i paren 0
    : ~ i brace 0
    // LD / ST just seen: its first argument must be a buffer
    : ~ i want_buf 0
    // a declaration's paren depth (-1 outside one), and whether the next
    // name declares (after its type, or a `,` of the declaration)
    : ~ i decl -1
    : ~ b want_decl F
    // helpers: the names that may be called, the one being declared (callable
    // once its body has ended, so none calls itself), and where in it we are:
    // 0 outside, 1 its parameters, 2 before its `{`, 3 its body
    : ~ String fns ( string_new )
    : ~ String fname ( string_new )
    : ~ i infn 0
    : ~ b novalue F
    ~ < k n {
        : i c ( slice_byte b k )
        ? | | == c 32 == c 10 | | == c 9 == c 13 == c 12 {
            = k + k 1
            continue
        } {}
        // comments
        ? & == c 47 < + k 1 n {
            : i d ( slice_byte b + k 1 )
            ? == d 47 { ~ & < k n != ( slice_byte b k ) 10 { = k + k 1 } continue } {}
            ? == d 42 {
                = k + k 2
                ~ & < + k 1 n ! & == ( slice_byte b k ) 42 == ( slice_byte b + k 1 ) 47 { = k + k 1 }
                ? >= + k 1 n { ^ ( __gkc_why `unterminated comment` `` ) } {}
                = k + k 2
                continue
            } {}
        } {}
        ? ( __gkc_alpha c ) {
            : i s0 k
            ~ & < k n | ( __gkc_alpha ( slice_byte b k ) ) ( __gkc_digit ( slice_byte b k ) ) { = k + k 1 }
            : String w ( __gkc_sub b s0 k )
            : s ws ( string_data w )
            ? ( __gkc_banned ws ) { ^ ( __gkc_why `name not allowed in a checked kernel` ws ) } {}
            ? == infn 2 { ^ ( __gkc_why `a helper's body follows its parameters` ( string_data fname ) ) } {}
            ? ( __gkc_eq ws `FN` ) {
                ? & & == infn 0 == brace 0 & == paren 0 == prev 0 {} { ^ ( __gkc_why `a helper is declared at the body's own top level` ws ) }
                : ~ String taken ( string_from bufs )
                ( string_push_str taken ( string_data fns ) )
                : GkcFn h ( __gkc_fn_head b k ( string_data taken ) )
                ? > ( string_len . h err ) 0 { ^ ( string_clone . h err ) } {}
                = fname ( string_clone . h name )
                = novalue . h novalue
                = infn 1
                = paren 1
                = k . h next
                = prev 0
                continue
            } {}
            // UNROLL is a hint on the loop right after it, nothing else
            ? ( __gkc_eq ws `UNROLL` ) {
                : ~ i j1 k
                ~ & < j1 n <= ( slice_byte b j1 ) 32 { = j1 + j1 1 }
                ? & & < + j1 2 n & == ( slice_byte b j1 ) 102 == ( slice_byte b + j1 1 ) 111 & == ( slice_byte b + j1 2 ) 114 | >= + j1 3 n ! | ( __gkc_alpha ( slice_byte b + j1 3 ) ) ( __gkc_digit ( slice_byte b + j1 3 ) ) {} { ^ ( __gkc_why `UNROLL goes right before a for loop` ws ) }
            } {}
            // A local declared without a value gets 0 (`inits`: where the
            // ` = 0` goes) — a C local read before it is given one is
            // undefined behaviour, not just a stale number.
            ? & != infn 1 & ! ( __gkc_type ws ) | want_decl == prev 2 {
                : ~ i j0 k
                ~ & < j0 n <= ( slice_byte b j0 ) 32 { = j0 + j0 1 }
                : i nc ? < j0 n ( slice_byte b j0 ) 0
                ? | want_decl & != nc 40 & != nc 41 != nc 42 {
                    ? & == nc 61 ! & < + j0 1 n == ( slice_byte b + j0 1 ) 61 {} { ( vec_push [i] inits * k 4 ) }
                    = decl paren
                    = want_decl F
                } {}
            } {}
            ? > want_buf 0 {
                ? ! ( __gkc_word_in bufs ws ) { ^ ( __gkc_why `LD / ST takes a buffer of this call` ws ) } {}
                // a 2-D window is read with LD2 / ST2, a 3-D one with LD3 /
                // ST3, and only they are
                : b two | == want_buf 5 == want_buf 6
                : b three | == want_buf 7 == want_buf 8
                ? & two ! ( __gkc_word_in w2 ws ) { ^ ( __gkc_why `LD2 / ST2 take a 2-D window (WIN2)` ws ) } {}
                ? & ! two ( __gkc_word_in w2 ws ) { ^ ( __gkc_why `a 2-D window is read with LD2 / ST2` ws ) } {}
                ? & three ! ( __gkc_word_in w3 ws ) { ^ ( __gkc_why `LD3 / ST3 take a 3-D window (WIN3)` ws ) } {}
                ? & ! three ( __gkc_word_in w3 ws ) { ^ ( __gkc_why `a 3-D window is read with LD3 / ST3` ws ) } {}
                ? & == want_buf 6 ! ( __gkc_word_in outs ws ) { ^ ( __gkc_why `ST2 into a window of a buffer that is not an output` ws ) } {}
                ? & == want_buf 8 ! ( __gkc_word_in outs ws ) { ^ ( __gkc_why `ST3 into a window of a buffer that is not an output` ws ) } {}
                ? & == want_buf 2 ! ( __gkc_word_in outs ws ) { ^ ( __gkc_why `ST into a buffer that is not an output` ws ) } {}
                ? & == want_buf 3 ! ( __gkc_word_in wbufs ws ) { ^ ( __gkc_why `LD16 / LD32 read a byte buffer (gk_call_bytes_in)` ws ) } {}
                ? & == want_buf 9 ! ( __gkc_word_in qbufs ws ) { ^ ( __gkc_why `LDQ reads a byte buffer (gk_call_bytes_in) that starts 16-byte aligned and holds at least 16 bytes` ws ) } {}
                ? & == want_buf 4 ! ( __gkc_word_in f4bufs ws ) { ^ ( __gkc_why `LD4 / LDV4 read an f32 device buffer that starts 16-byte aligned and holds at least 4 elements, or a SHARED_F array of a multiple of 4` ws ) } {}
                = want_buf 0
            } {}
            // a call: only LD / ST and the math list
            : ~ i j k
            ~ & < j n | == ( slice_byte b j ) 32 | == ( slice_byte b j ) 9 == ( slice_byte b j ) 10 { = j + j 1 }
            ? & < j n == ( slice_byte b j ) 40 {
                ? | ( __gkc_callable ws ) | ( __gkc_vecfn ws ) ( __gkc_word_in ( string_data fns ) ws ) {} { ^ ( __gkc_why `call to a function outside the checked list` ws ) }
                ? ( __gkc_eq ws `LD` ) { = want_buf 1 } {}
                ? ( __gkc_eq ws `ST` ) { = want_buf 2 } {}
                ? | ( __gkc_eq ws `LD16` ) ( __gkc_eq ws `LD32` ) { = want_buf 3 } {}
                ? ( __gkc_word_in `LD4 LDV4` ws ) { = want_buf 4 } {}
                ? ( __gkc_eq ws `LDQ` ) { = want_buf 9 } {}
                ? ( __gkc_eq ws `LD2` ) { = want_buf 5 } {}
                ? ( __gkc_eq ws `ST2` ) { = want_buf 6 } {}
                ? ( __gkc_eq ws `LD3` ) { = want_buf 7 } {}
                ? ( __gkc_eq ws `ST3` ) { = want_buf 8 } {}
            } {}
            = prev ? ( __gkc_type ws ) 2 ? ( __gkc_word_in `return` ws ) 0 1
            continue
        } {}
        ? ( __gkc_digit c ) {
            // a number: digits, `.`, an exponent and its sign, x/X, suffixes
            ~ & < k n | | ( __gkc_digit ( slice_byte b k ) ) ( __gkc_alpha ( slice_byte b k ) ) | == ( slice_byte b k ) 46 & | == ( slice_byte b k ) 43 == ( slice_byte b k ) 45 | == ( slice_byte b - k 1 ) 101 == ( slice_byte b - k 1 ) 69 { = k + k 1 }
            = prev 1
            continue
        } {}
        // `.5`
        ? & == c 46 & < + k 1 n ( __gkc_digit ( slice_byte b + k 1 ) ) {
            = k + k 1
            ~ & < k n | | ( __gkc_digit ( slice_byte b k ) ) ( __gkc_alpha ( slice_byte b k ) ) | == ( slice_byte b k ) 46 & | == ( slice_byte b k ) 43 == ( slice_byte b k ) 45 | == ( slice_byte b - k 1 ) 101 == ( slice_byte b - k 1 ) 69 { = k + k 1 }
            = prev 1
            continue
        } {}
        // `.x` of a value: a component. (No type a body can name has other
        // members, and none is reached through an address.)
        ? & & == c 46 == prev 1 < + k 1 n {
            : i m ( slice_byte b + k 1 )
            ? & & >= m 119 <= m 122 | >= + k 2 n ! | ( __gkc_alpha ( slice_byte b + k 2 ) ) ( __gkc_digit ( slice_byte b + k 2 ) ) {
                = k + k 2
                continue
            } {}
        } {}
        ? | | | == c 35 == c 34 == c 39 | | == c 91 == c 93 | == c 46 == c 92 { ^ ( __gkc_why `character not allowed in a checked kernel` ( string_data ( __gkc_char c ) ) ) } {}
        ? | | == c 64 == c 36 == c 96 { ^ ( __gkc_why `character not allowed in a checked kernel` ( string_data ( __gkc_char c ) ) ) } {}
        ? & == c 45 & < + k 1 n == ( slice_byte b + k 1 ) 62 { ^ ( __gkc_why `member access through a pointer` `->` ) } {}
        // `*`: only between two operands (a product), never after a type
        ? == c 42 {
            ? & == prev 1 ! & < + k 1 n == ( slice_byte b + k 1 ) 41 {} { ^ ( __gkc_why `a pointer type or dereference` `*` ) }
            = k + k 1
            ? & < k n == ( slice_byte b k ) 61 { = k + k 1 } {}  // *=
            = prev 0
            continue
        } {}
        // `&`: `&&`, `&=`, or between two operands; never an address
        ? == c 38 {
            ? & < + k 1 n == ( slice_byte b + k 1 ) 38 { = k + k 2 = prev 0 continue } {}
            ? == prev 1 {} { ^ ( __gkc_why `taking an address` `&` ) }
            = k + k 1
            ? & < k n == ( slice_byte b k ) 61 { = k + k 1 } {}
            = prev 0
            continue
        } {}
        ? == c 40 { = paren + paren 1 = prev 0 = k + k 1 continue } {}
        ? == c 41 { = paren - paren 1 ? < paren 0 { ^ ( __gkc_why `unbalanced )` `` ) } {} ? < paren decl { = decl -1 } {} ? & == infn 1 == paren 0 { = infn 2 = prev 0 } { = prev 1 } = k + k 1 continue } {}
        ? == c 59 { = decl -1 = want_decl F = prev 0 = k + k 1 continue } {}
        ? & == c 44 == paren decl { = want_decl T = prev 0 = k + k 1 continue } {}
        ? == c 123 { ? == infn 2 { = infn 3 } {} = brace + brace 1 = prev 0 = k + k 1 continue } {}
        ? == infn 2 { ^ ( __gkc_why `a helper's body follows its parameters` ( string_data fname ) ) } {}
        ? == c 125 { = brace - brace 1 ? < brace 0 { ^ ( __gkc_why `unbalanced }` `` ) } {}
            ? & == infn 3 == brace 0 {
                ? novalue {} { ( vec_push [i] inits + * k 4 1 ) }
                ( vec_push [i] inits + * + k 1 4 2 )
                ( string_push_char fns 32 ) ( string_push_str fns ( string_data fname ) )
                = infn 0
            } {}
            = prev 0
            = k + k 1
            continue
        } {}
        // any other operator or punctuation
        ? ( __gkc_word_in `43 45 47 37 61 60 62 33 126 94 124 63 58 59 44` ( nurl_str_int c ) ) { = prev 0 = k + k 1 continue } {}
        ^ ( __gkc_why `character not allowed in a checked kernel` ( string_data ( __gkc_char c ) ) )
    }
    ? | | != paren 0 != brace 0 != infn 0 { ^ ( __gkc_why `unbalanced ( ) or { } in the kernel body` `` ) } {}
    ^ ( string_new )
}

// A name a binding may have: a plain identifier, not reserved.
@ __gkc_name_ok s w → b {
    ? ( __gkc_ident w ) {} { ^ F }
    ? | | ( __gkc_banned w ) ( __gkc_callable w ) ( __gkc_word_in `gid nthreads tid bid bdim nblocks UNROLL` w ) { ^ F } {}
    ^ T
}

@ __gkc_ty i kind → s { ? ( __gkc_isf kind ) { ^ `double` } {} ^ `long long` }

// An f64 binding (input, output or view)?
@ __gkc_isf i kind → b { ^ | | | == kind 0 == kind 1 == kind 6 == kind 10 }

// The length binding `k` is bound with (-1: a scalar).
@ __gkc_blen GkCall c i k → i {
    : i kd ( vec_at [i] . c kinds k )
    : i sl ( vec_at [i] . c slots k )
    // (measured on the very bytes the launch hands over: the source's checks
    // and its arguments cannot mean two different buffers)
    ? | | <= kd 3 == kd 6 | == kd 7 | == kd 10 == kd 11 { ^ / ( slice_len [u] ( __gkc_host_bytes c kd sl ) ) 8 } {}
    ^ -1
}

// Which length each buffer's checks compare against: the first buffer bound
// with the same length (its own index when none before it is). Buffers of
// one length share one bound, so a kernel indexing several of them by one
// index (a tree's parallel node arrays) checks that index once.
@ __gkc_groups GkCall c → ( Vec i ) {
    : i nb ( vec_len [String] . c names )
    : ~ ( Vec i ) g ( vec_with_cap [i] nb )
    : ~ i k 0
    ~ < k nb {
        : i ln ( __gkc_blen c k )
        : ~ i r k
        ? >= ln 0 {
            : ~ i j 0
            ~ < j k { ? == ( __gkc_blen c j ) ln { = r j = j k } { = j + j 1 } }
        } {}
        ( vec_push [i] g r )
        = k + k 1
    }
    ^ g
}

// The accessors every checked kernel's source starts with. A load is
// clamped into its buffer: an index outside it reads the buffer's LAST
// element, never memory past it (an empty binding is one zero element).
// On a GPU the clamp is the cheap form; the `32` loads, used when every
// buffer of a launch has 1 to 2^32 - 1 elements, clamp with one 32-bit
// min of the index's low half (64-bit arithmetic there kept a loop's loads
// from being strength-reduced and ran a convolution 1.8x slower) — the same
// last element for any index below 2^32 either way, and still an element of
// the buffer beyond it. A store outside its buffer does nothing.
@ __gkc_header → s {
    ^ `#ifndef __GK_CHECKED_H
#define __GK_CHECKED_H
#ifdef __CUDACC__
static __device__ inline double __gk_ldd(const double* p, long long n, long long i) { return p[(unsigned long long)i < (unsigned long long)n ? i : (n > 0 ? n - 1 : 0)]; }
static __device__ inline float __gk_ldf(const float* p, long long n, long long i) { return p[(unsigned long long)i < (unsigned long long)n ? i : (n > 0 ? n - 1 : 0)]; }
static __device__ inline long long __gk_ldl(const long long* p, long long n, long long i) { return p[(unsigned long long)i < (unsigned long long)n ? i : (n > 0 ? n - 1 : 0)]; }
static __device__ inline double __gk_ldd32(const double* p, long long n, long long i) { return p[min((unsigned)i, (unsigned)n - 1u)]; }
static __device__ inline float __gk_ldf32(const float* p, long long n, long long i) { return p[min((unsigned)i, (unsigned)n - 1u)]; }
static __device__ inline long long __gk_ldl32(const long long* p, long long n, long long i) { return p[min((unsigned)i, (unsigned)n - 1u)]; }
static __device__ inline float __gk_h2f(unsigned short h) { float f; asm("cvt.f32.f16 %0, %1;" : "=f"(f) : "h"(h)); return f; }
static __device__ inline float __gk_b2f(unsigned short h) { return __uint_as_float(((unsigned int)h) << 16); }
#if __CUDA_ARCH__ >= 800
static __device__ inline unsigned __gk_hpack2(float lo, float hi) { unsigned r; asm("cvt.rn.f16x2.f32 %0, %1, %2;" : "=r"(r) : "f"(hi), "f"(lo)); return r; }
#else
static __device__ inline unsigned __gk_hpack2(float lo, float hi) { unsigned short l, h; asm("cvt.rn.f16.f32 %0, %1;" : "=h"(l) : "f"(lo)); asm("cvt.rn.f16.f32 %0, %1;" : "=h"(h) : "f"(hi)); return (unsigned)l | ((unsigned)h << 16); }
#endif
#define HPACK2(lo, hi) __gk_hpack2((float)(lo), (float)(hi))
static __device__ inline int __gk_dp4a(int a, int b, int c) {
#if __CUDA_ARCH__ >= 610
    int d; asm("dp4a.s32.s32 %0, %1, %2, %3;" : "=r"(d) : "r"(a), "r"(b), "r"(c)); return d;
#else
    for (int k = 0; k < 4; k++) { c += (int)(signed char)(a >> (8 * k)) * (int)(signed char)(b >> (8 * k)); }
    return c;
#endif
}
#define DP4A(a, b, c) __gk_dp4a((int)(a), (int)(b), (int)(c))
#define PERM(x, y, s) ((unsigned int)__byte_perm((unsigned int)(x), (unsigned int)(y), (unsigned int)(s)))
static __device__ inline long long __gk_fkey(float x) { int b = __float_as_int(x); if (b == (int)0x80000000) { b = 0; } return b < 0 ? (long long)(b ^ 0x7fffffff) : (long long)b; }
static __device__ inline float __gk_ldh(const unsigned short* p, long long n, long long i) { return __gk_h2f(p[(unsigned long long)i < (unsigned long long)n ? i : (n > 0 ? n - 1 : 0)]); }
static __device__ inline float __gk_ldb(const unsigned short* p, long long n, long long i) { return __gk_b2f(p[(unsigned long long)i < (unsigned long long)n ? i : (n > 0 ? n - 1 : 0)]); }
static __device__ inline float __gk_ldh32(const unsigned short* p, long long n, long long i) { return __gk_h2f(p[min((unsigned)i, (unsigned)n - 1u)]); }
static __device__ inline float __gk_ldb32(const unsigned short* p, long long n, long long i) { return __gk_b2f(p[min((unsigned)i, (unsigned)n - 1u)]); }
#define UNROLL _Pragma("unroll")
#define __GK_ASSUME(c) __builtin_assume(c)
#else
__attribute__((noinline, cold)) static double __gk_ldd0(const double* p, long long n) { return p[n > 0 ? n - 1 : 0]; }
__attribute__((noinline, cold)) static float __gk_ldf0(const float* p, long long n) { return p[n > 0 ? n - 1 : 0]; }
__attribute__((noinline, cold)) static long long __gk_ldl0(const long long* p, long long n) { return p[n > 0 ? n - 1 : 0]; }
static inline double __gk_ldd(const double* p, long long n, long long i) { if (__builtin_expect((unsigned long long)i >= (unsigned long long)n, 0)) return __gk_ldd0(p, n); return p[i]; }
static inline float __gk_ldf(const float* p, long long n, long long i) { if (__builtin_expect((unsigned long long)i >= (unsigned long long)n, 0)) return __gk_ldf0(p, n); return p[i]; }
static inline long long __gk_ldl(const long long* p, long long n, long long i) { if (__builtin_expect((unsigned long long)i >= (unsigned long long)n, 0)) return __gk_ldl0(p, n); return p[i]; }
#define __gk_ldd32 __gk_ldd
#define __gk_ldf32 __gk_ldf
#define __gk_ldl32 __gk_ldl
// (the host's: from a 32-bit word — on 16-bit registers the shifts and masks
// stall on partial-register merges, 1.17x the cost)
static inline float __gk_h2f(unsigned int h) {
    unsigned int sign = (h >> 15) << 31, e = (h >> 10) & 31u, m = h & 1023u, bits;
    if (e == 0u) {
        if (m == 0u) bits = sign;
        else { int ex = 113; while (!(m & 1024u)) { m <<= 1; ex--; } bits = sign | ((unsigned int)ex << 23) | ((m & 1023u) << 13); }
    } else if (e == 31u) bits = sign | 0x7F800000u | (m << 13);
    else bits = sign | ((e + 112u) << 23) | (m << 13);
    union { unsigned int u; float f; } c; c.u = bits; return c.f;
}
static inline float __gk_b2f(unsigned short h) { union { unsigned int u; float f; } c; c.u = ((unsigned int)h) << 16; return c.f; }
static inline unsigned __gk_f2h(float f) {
    union { float f; unsigned u; } c; c.f = f;
    unsigned x = c.u, sign = (x >> 16) & 0x8000u, mant = x & 0x7fffffu;
    int e = (int)((x >> 23) & 255u) - 127 + 15;
    if (((x >> 23) & 255u) == 255u) return sign | 0x7c00u | (mant ? 0x200u : 0u);
    if (e >= 31) return sign | 0x7c00u;
    if (e <= 0) {
        if (e < -10) return sign;
        mant |= 0x800000u;
        unsigned sh = (unsigned)(14 - e), h = mant >> sh, rem = mant & ((1u << sh) - 1u), half = 1u << (sh - 1);
        if (rem > half || (rem == half && (h & 1u))) h++;
        return sign | h;
    }
    unsigned h = ((unsigned)e << 10) | (mant >> 13), rem = mant & 0x1fffu;
    if (rem > 0x1000u || (rem == 0x1000u && (h & 1u))) h++;
    return sign | h;
}
static inline unsigned __gk_hpack2(float lo, float hi) { return __gk_f2h(lo) | (__gk_f2h(hi) << 16); }
#define HPACK2(lo, hi) __gk_hpack2((float)(lo), (float)(hi))
static inline int __gk_dp4a(int a, int b, int c) {
    for (int k = 0; k < 4; k++) { c += (int)(signed char)(a >> (8 * k)) * (int)(signed char)(b >> (8 * k)); }
    return c;
}
#define DP4A(a, b, c) __gk_dp4a((int)(a), (int)(b), (int)(c))
static inline unsigned int __gk_perm(unsigned int x, unsigned int y, unsigned int s) {
    unsigned long long v = ((unsigned long long)y << 32) | x; unsigned int r = 0u;
    for (int n = 0; n < 4; n++) { r |= (unsigned int)((v >> (8u * ((s >> (4 * n)) & 7u))) & 255u) << (8 * n); }
    return r;
}
#define PERM(x, y, s) __gk_perm((unsigned int)(x), (unsigned int)(y), (unsigned int)(s))
static inline long long __gk_fkey(float x) { union { float f; int i; } c; c.f = x; int b = c.i; if (b == (int)0x80000000) { b = 0; } return b < 0 ? (long long)(b ^ 0x7fffffff) : (long long)b; }
__attribute__((noinline, cold)) static unsigned short __gk_ldu0(const unsigned short* p, long long n) { return p[n > 0 ? n - 1 : 0]; }
static inline float __gk_ldh(const unsigned short* p, long long n, long long i) { if (__builtin_expect((unsigned long long)i >= (unsigned long long)n, 0)) return __gk_h2f(__gk_ldu0(p, n)); return __gk_h2f(p[i]); }
static inline float __gk_ldb(const unsigned short* p, long long n, long long i) { if (__builtin_expect((unsigned long long)i >= (unsigned long long)n, 0)) return __gk_b2f(__gk_ldu0(p, n)); return __gk_b2f(p[i]); }
#define __gk_ldh32 __gk_ldh
#define __gk_ldb32 __gk_ldb
#define UNROLL
#define __GK_ASSUME(c) do { if (!(c)) __builtin_unreachable(); } while (0)
#endif
static __device__ inline void __gk_std(double* p, long long n, long long i, double v) { if ((unsigned long long)i < (unsigned long long)n) p[i] = v; }
static __device__ inline void __gk_stf(float* p, long long n, long long i, float v) { if ((unsigned long long)i < (unsigned long long)n) p[i] = v; }
static __device__ inline void __gk_stl(long long* p, long long n, long long i, long long v) { if ((unsigned long long)i < (unsigned long long)n) p[i] = v; }
static __device__ inline void __gk_stu8(unsigned char* p, long long n, long long i, unsigned int v) { if ((unsigned long long)i < (unsigned long long)n) p[i] = (unsigned char)v; }
#ifdef __CUDACC__
static __device__ inline void __gk_stu8_32(unsigned char* p, long long n, long long i, unsigned int v) { if ((unsigned)i < (unsigned)n) p[(unsigned)i] = (unsigned char)v; }
#else
#define __gk_stu8_32 __gk_stu8
#endif
// A window's index, evaluated once (an index may have a side effect):
// its own inside the window, else 0; a store outside it is dropped.
// Compared signed, inside a lambda the compiler inlines before it looks at
// the loop, so a loop counted to LEN folds the check away — an unsigned
// compare, or the same compare in a helper function, stays in the loop.
#ifdef __cplusplus
#define __GK_WI(i, l) ([&]() { long long __gk_k = (long long)(i); return (__gk_k >= 0 && __gk_k < (l)) ? __gk_k : 0LL; }())
#define __GK_WST(p, o, l, s, i, v) ([&]() { long long __gk_k = (long long)(i); auto __gk_v = (v); if (__gk_k >= 0 && __gk_k < (l)) (p)[(o) + __gk_k * (s)] = __gk_v; }())
#define __GK_WST2(p, o, nr, s, nc, r, c, v) ([&]() { long long __gk_r = (long long)(r); long long __gk_c = (long long)(c); auto __gk_v = (v); if (__gk_r >= 0 && __gk_r < (nr) && __gk_c >= 0 && __gk_c < (nc)) (p)[(o) + __gk_r * (s) + __gk_c] = __gk_v; }())
#define __GK_WST3(p, o, np, ps, nr, s, nc, q, r, c, v) ([&]() { long long __gk_q = (long long)(q); long long __gk_r = (long long)(r); long long __gk_c = (long long)(c); auto __gk_v = (v); if (__gk_q >= 0 && __gk_q < (np) && __gk_r >= 0 && __gk_r < (nr) && __gk_c >= 0 && __gk_c < (nc)) (p)[(o) + __gk_q * (ps) + __gk_r * (s) + __gk_c] = __gk_v; }())
#else
// (C — the static backend's translation: GNU statement expressions, which
// gcc, clang and zig take; the same single evaluation, inline)
#define __GK_WI(i, l) ({ long long __gk_k = (long long)(i); (__gk_k >= 0 && __gk_k < (l)) ? __gk_k : 0LL; })
#define __GK_WST(p, o, l, s, i, v) ({ long long __gk_k = (long long)(i); __typeof__(v) __gk_v = (v); if (__gk_k >= 0 && __gk_k < (l)) (p)[(o) + __gk_k * (s)] = __gk_v; })
#define __GK_WST2(p, o, nr, s, nc, r, c, v) ({ long long __gk_r = (long long)(r); long long __gk_c = (long long)(c); __typeof__(v) __gk_v = (v); if (__gk_r >= 0 && __gk_r < (nr) && __gk_c >= 0 && __gk_c < (nc)) (p)[(o) + __gk_r * (s) + __gk_c] = __gk_v; })
#define __GK_WST3(p, o, np, ps, nr, s, nc, q, r, c, v) ({ long long __gk_q = (long long)(q); long long __gk_r = (long long)(r); long long __gk_c = (long long)(c); __typeof__(v) __gk_v = (v); if (__gk_q >= 0 && __gk_q < (np) && __gk_r >= 0 && __gk_r < (nr) && __gk_c >= 0 && __gk_c < (nc)) (p)[(o) + __gk_q * (ps) + __gk_r * (s) + __gk_c] = __gk_v; })
#endif
// A window's fit: do a steps of s go past b (a, b >= 0, s >= 1)? A
// multiply while both factors are below 2^31 (the product cannot
// overflow), the division only past that: a window opened inside a loop
// is then a handful of instructions, not a 64-bit divide.
#define __GK_PAST(a, s, b) ((((unsigned long long)(a) | (unsigned long long)(s)) >> 31) == 0 ? (unsigned long long)(a) * (unsigned long long)(s) > (unsigned long long)(b) : (unsigned long long)(a) > (unsigned long long)(b) / (unsigned long long)(s))
// (a 3-D window's: do a1 steps of s1 and a2 of s2 together go past b)
#define __GK_PAST2(a1, s1, a2, s2, b) ((((unsigned long long)(a1) | (unsigned long long)(s1) | (unsigned long long)(a2) | (unsigned long long)(s2)) >> 31) == 0 ? (unsigned long long)(a1) * (unsigned long long)(s1) + (unsigned long long)(a2) * (unsigned long long)(s2) > (unsigned long long)(b) : (__GK_PAST((a2), (s2), (b)) || __GK_PAST((a1), (s1), (unsigned long long)(b) - (unsigned long long)(a2) * (unsigned long long)(s2))))
#ifdef __CUDACC__
static __device__ inline unsigned int __gk_ldu8(const unsigned char* p, long long n, long long i) { return p[(unsigned long long)i < (unsigned long long)n ? i : n - 1]; }
static __device__ inline unsigned int __gk_ldu16(const unsigned char* p, long long n, long long i) { unsigned long long w = (unsigned long long)i >> 1, m = (unsigned long long)n >> 1; return ((const unsigned short*)p)[w < m ? w : m - 1]; }
static __device__ inline unsigned int __gk_ldu32(const unsigned char* p, long long n, long long i) { unsigned long long w = (unsigned long long)i >> 2, m = (unsigned long long)n >> 2; return ((const unsigned int*)p)[w < m ? w : m - 1]; }
#else
// (the host's: a predicted branch, the out-of-range side a cold call, as
// LD's — a select would lengthen every dependent chain)
__attribute__((noinline, cold)) static unsigned int __gk_ldu8_0(const unsigned char* p, long long n) { return p[n - 1]; }
__attribute__((noinline, cold)) static unsigned int __gk_ldu16_0(const unsigned char* p, long long n) { return ((const unsigned short*)p)[((unsigned long long)n >> 1) - 1]; }
__attribute__((noinline, cold)) static unsigned int __gk_ldu32_0(const unsigned char* p, long long n) { return ((const unsigned int*)p)[((unsigned long long)n >> 2) - 1]; }
static inline unsigned int __gk_ldu8(const unsigned char* p, long long n, long long i) { if (__builtin_expect((unsigned long long)i >= (unsigned long long)n, 0)) return __gk_ldu8_0(p, n); return p[i]; }
static inline unsigned int __gk_ldu16(const unsigned char* p, long long n, long long i) { unsigned long long w = (unsigned long long)i >> 1; if (__builtin_expect(w >= ((unsigned long long)n >> 1), 0)) return __gk_ldu16_0(p, n); return ((const unsigned short*)p)[w]; }
static inline unsigned int __gk_ldu32(const unsigned char* p, long long n, long long i) { unsigned long long w = (unsigned long long)i >> 2; if (__builtin_expect(w >= ((unsigned long long)n >> 2), 0)) return __gk_ldu32_0(p, n); return ((const unsigned int*)p)[w]; }
#endif
#ifdef __CUDACC__
static __device__ inline unsigned int __gk_ldu8_32(const unsigned char* p, long long n, long long i) { return p[min((unsigned)i, (unsigned)n - 1u)]; }
static __device__ inline unsigned int __gk_ldu16_32(const unsigned char* p, long long n, long long i) { return ((const unsigned short*)p)[min((unsigned)i >> 1, ((unsigned)n >> 1) - 1u)]; }
static __device__ inline unsigned int __gk_ldu32_32(const unsigned char* p, long long n, long long i) { return ((const unsigned int*)p)[min((unsigned)i >> 2, ((unsigned)n >> 2) - 1u)]; }
#else
#define __gk_ldu8_32 __gk_ldu8
#define __gk_ldu16_32 __gk_ldu16
#define __gk_ldu32_32 __gk_ldu32
#endif
// Bytes in pieces: p is their table, n its bytes — the shift from a byte
// to its piece, then an address and a length for each. A piece that is not
// there has the address 0, and is read as zeros.
#ifdef __CUDACC__
#define __GK_PIECE_FN static __device__ inline
#else
#define __GK_PIECE_FN static inline
#endif
// (where byte i lies, aligned to its load of w bytes; 0: no piece has all w)
__GK_PIECE_FN unsigned long long __gk_piece(const unsigned char* p, long long n, long long i, unsigned long long w) {
    const unsigned long long* t = (const unsigned long long*)p;
    unsigned long long u = (unsigned long long)i & ~(w - 1), s = t[0], k = u >> s;
    if (k >= ((unsigned long long)n - 8) / 16) return 0;
    unsigned long long a = t[1 + 2 * k], b = t[2 + 2 * k], o = u - (k << s);
    return a != 0 && o + w <= b ? a + o : 0;
}
__GK_PIECE_FN unsigned int __gk_ldp32(const unsigned char* p, long long n, long long i) { unsigned long long a = __gk_piece(p, n, i, 4); return a != 0 ? *(const unsigned int*)a : 0; }
__GK_PIECE_FN unsigned int __gk_ldp16(const unsigned char* p, long long n, long long i) { unsigned long long a = __gk_piece(p, n, i, 2); return a != 0 ? *(const unsigned short*)a : 0; }
__GK_PIECE_FN unsigned int __gk_ldp8(const unsigned char* p, long long n, long long i) { unsigned long long a = __gk_piece(p, n, i, 1); return a != 0 ? *(const unsigned char*)a : 0; }
// A byte window's word (w = 2 or 4 bytes): the aligned word holding window
// byte i when the whole word lies inside the window [wo, wo + wl); else the
// window's first whole word; a window with none (or a strided one) reads
// the buffer's word at its byte, clamped as LD16 / LD32 of the buffer are.
#ifdef __CUDACC__
static __device__ inline
#else
static inline
#endif
unsigned int __gk_wword(const unsigned char* p, long long n, long long wo, long long wl, long long ws, long long i, int w) {
    long long m = (long long)(w - 1);
    if (ws == 1) {
        long long a = (wo + i) & ~m;
        if (!(i >= 0 && i < wl && a >= wo && a + m < wo + wl)) { a = (wo + m) & ~m; }
        if (a >= wo && a + m < wo + wl) { return w == 4 ? (unsigned int)*(const unsigned int*)(p + a) : (unsigned int)*(const unsigned short*)(p + a); }
    }
    long long b = wo + (i >= 0 && i < wl ? i : 0) * ws;
    return w == 4 ? __gk_ldu32_32(p, n, b) : __gk_ldu16_32(p, n, b);
}
#define LD16(b, i) __GK_LD16_##b(i)
#define LD32(b, i) __GK_LD32_##b(i)
#define LD4(b, i, a0, a1, a2, a3) __GK_LD4_##b(i, a0, a1, a2, a3)
#define LDQ(b, i, a0, a1, a2, a3) __GK_LDQ_##b(i, a0, a1, a2, a3)
#define WIN(w, b, off, len) long long __gk_wo_##w = (long long)(off); long long __gk_wl_##w = (long long)(len); long long __gk_ws_##w = 1; __GK_WCHK_##b(__gk_wo_##w, __gk_wl_##w, __gk_ws_##w)
#define WINS(w, b, off, len, st) long long __gk_wo_##w = (long long)(off); long long __gk_wl_##w = (long long)(len); long long __gk_ws_##w = (long long)(st); __GK_WCHK_##b(__gk_wo_##w, __gk_wl_##w, __gk_ws_##w)
#define LEN(w) __gk_wl_##w
#define WIN2(w, b, off, nr, st, nc) long long __gk_wo_##w = (long long)(off); long long __gk_wr_##w = (long long)(nr); long long __gk_ws_##w = (long long)(st); long long __gk_wc_##w = (long long)(nc); __GK_WCHK2_##b(__gk_wo_##w, __gk_wr_##w, __gk_ws_##w, __gk_wc_##w)
#define ROWS(w) __gk_wr_##w
#define COLS(w) __gk_wc_##w
#define LD2(w, r, c) __GK_LD2_##w(r, c)
#define ST2(w, r, c, v) __GK_ST2_##w(r, c, v)
#define WIN3(w, b, off, np, ps, nr, st, nc) long long __gk_wo_##w = (long long)(off); long long __gk_wp_##w = (long long)(np); long long __gk_wq_##w = (long long)(ps); long long __gk_wr_##w = (long long)(nr); long long __gk_ws_##w = (long long)(st); long long __gk_wc_##w = (long long)(nc); __GK_WCHK3_##b(__gk_wo_##w, __gk_wp_##w, __gk_wq_##w, __gk_wr_##w, __gk_ws_##w, __gk_wc_##w)
#define PLANES(w) __gk_wp_##w
#define LD3(w, q, r, c) __GK_LD3_##w(q, r, c)
#define ST3(w, q, r, c, v) __GK_ST3_##w(q, r, c, v)
#define F16(h) __gk_h2f((unsigned short)(h))
#ifdef __CUDACC__
#define __GK_LD4N(p, n, i, a0, a1, a2, a3) do { float4 __gk_v = ((const float4*)(p))[min((unsigned)((i) >> 2), ((unsigned)(n) >> 2) - 1u)]; (a0) = __gk_v.x; (a1) = __gk_v.y; (a2) = __gk_v.z; (a3) = __gk_v.w; } while (0)
#define __GK_LD4W(p, n, i, a0, a1, a2, a3) do { unsigned long long __gk_g = (unsigned long long)(i) >> 2, __gk_m = (unsigned long long)(n) >> 2; float4 __gk_v = ((const float4*)(p))[__gk_g < __gk_m ? __gk_g : __gk_m - 1]; (a0) = __gk_v.x; (a1) = __gk_v.y; (a2) = __gk_v.z; (a3) = __gk_v.w; } while (0)
#else
__attribute__((noinline, cold)) static const float* __gk_ld4_0(const float* p, long long n) { return p + 4 * (((unsigned long long)n >> 2) - 1); }
#define __GK_LD4W(p, n, i, a0, a1, a2, a3) do { unsigned long long __gk_g = (unsigned long long)(i) >> 2; const float* __gk_q = __builtin_expect(__gk_g < ((unsigned long long)(n) >> 2), 1) ? (p) + 4 * __gk_g : __gk_ld4_0((p), (n)); (a0) = __gk_q[0]; (a1) = __gk_q[1]; (a2) = __gk_q[2]; (a3) = __gk_q[3]; } while (0)
#define __GK_LD4N __GK_LD4W
#endif
// LDQ: the 16-byte group of a byte buffer holding byte i (the last whole
// group past the end), as four 32-bit words.
#ifdef __CUDACC__
#define __GK_LDQN(p, n, i, a0, a1, a2, a3) do { uint4 __gk_v = ((const uint4*)(p))[min((unsigned)((i) >> 4), ((unsigned)(n) >> 4) - 1u)]; (a0) = __gk_v.x; (a1) = __gk_v.y; (a2) = __gk_v.z; (a3) = __gk_v.w; } while (0)
#define __GK_LDQW(p, n, i, a0, a1, a2, a3) do { unsigned long long __gk_g = (unsigned long long)(i) >> 4, __gk_m = (unsigned long long)(n) >> 4; uint4 __gk_v = ((const uint4*)(p))[__gk_g < __gk_m ? __gk_g : __gk_m - 1]; (a0) = __gk_v.x; (a1) = __gk_v.y; (a2) = __gk_v.z; (a3) = __gk_v.w; } while (0)
#else
#define __GK_LDQW(p, n, i, a0, a1, a2, a3) do { unsigned long long __gk_g = (unsigned long long)(i) >> 4, __gk_m = (unsigned long long)(n) >> 4; const unsigned char* __gk_q = (const unsigned char*)(p) + 16 * (__gk_g < __gk_m ? __gk_g : __gk_m - 1); unsigned int __gk_w[4]; __builtin_memcpy(__gk_w, __gk_q, 16); (a0) = __gk_w[0]; (a1) = __gk_w[1]; (a2) = __gk_w[2]; (a3) = __gk_w[3]; } while (0)
#define __GK_LDQN __GK_LDQW
#endif
#define BF16(h) __gk_b2f((unsigned short)(h))
// A float's order-preserving key: FKEY(a) < FKEY(b) exactly when a < b, and
// equal exactly when a == b (-0 is +0's key) — for NaN-free values. An exact
// threshold search over the 2^32 keys takes 32 halvings (a top-k).
#define FKEY(x) __gk_fkey((float)(x))
#ifdef __CUDACC__
static __device__ inline void __gk_std32(double* p, long long n, long long i, double v) { if ((unsigned)i < (unsigned)n) p[(unsigned)i] = v; }
static __device__ inline void __gk_stf32(float* p, long long n, long long i, float v) { if ((unsigned)i < (unsigned)n) p[(unsigned)i] = v; }
static __device__ inline void __gk_stl32(long long* p, long long n, long long i, long long v) { if ((unsigned)i < (unsigned)n) p[(unsigned)i] = v; }
#else
#define __gk_std32 __gk_std
#define __gk_stf32 __gk_stf
#define __gk_stl32 __gk_stl
#endif
#define LD(b, i) __GK_LD_##b(i)
#define ST(b, i, v) __GK_ST_##b(i, v)
#define LOCAL_D(nm, N) __GK_LC_##nm
#define LOCAL_F(nm, N) __GK_LC_##nm
#define LOCAL_L(nm, N) __GK_LC_##nm
#endif
`
}

// What a body with vectors, helpers or bit casts needs besides: a source of its
// own, so that a kernel without them is built from what it always was.
@ __gkc_vec_header → s {
    ^ `#ifndef __GK_VEC_H
#define __GK_VEC_H
#define LDV4(b, i) __GK_LDV4_##b(i)
#define AS_FLOAT(u) __gk_u2f((unsigned int)(u))
#define AS_UINT(f) __gk_f2u((float)(f))
#define CLZ(u) __gk_clz((unsigned int)(u))
#define POPC(u) __gk_popc((unsigned int)(u))
#ifdef __CUDACC__
#define __GK_VF static __device__ __forceinline__
#define __GK_VM __device__ __forceinline__
#else
#define __GK_VF static inline __attribute__((always_inline))
#define __GK_VM inline __attribute__((always_inline))
#endif
#ifdef __CUDACC__
__GK_VF int __gk_clz(unsigned int u) { return __clz((int)u); }
__GK_VF int __gk_popc(unsigned int u) { return __popc(u); }
#else
__GK_VF int __gk_clz(unsigned int u) { return u != 0u ? __builtin_clz(u) : 32; }
__GK_VF int __gk_popc(unsigned int u) { return __builtin_popcount(u); }
#endif
__GK_VF float __gk_u2f(unsigned int u) { union { unsigned int u; float f; } c; c.u = u; return c.f; }
__GK_VF unsigned int __gk_f2u(float f) { union { unsigned int u; float f; } c; c.f = f; return c.u; }
#ifdef __cplusplus
// A helper: a function of the body's own, inlined where it is called. It sees
// what is declared above it; its parameters are values.
#define FN(ret, name, ...) auto name = [&](__VA_ARGS__) __attribute__((always_inline)) -> ret
struct vec2 { float x, y; __GK_VM vec2(float a = 0.0f) : x(a), y(a) {} __GK_VM vec2(float a, float b) : x(a), y(b) {} };
struct vec3 { float x, y, z; __GK_VM vec3(float a = 0.0f) : x(a), y(a), z(a) {} __GK_VM vec3(float a, float b, float c) : x(a), y(b), z(c) {} __GK_VM vec3(vec2 a, float c) : x(a.x), y(a.y), z(c) {} };
struct vec4 { float x, y, z, w; __GK_VM vec4(float a = 0.0f) : x(a), y(a), z(a), w(a) {} __GK_VM vec4(float a, float b, float c, float d) : x(a), y(b), z(c), w(d) {} __GK_VM vec4(vec3 a, float d) : x(a.x), y(a.y), z(a.z), w(d) {} };
#define __GK_VOP(o) \\
__GK_VF vec2 operator o(vec2 a, vec2 b) { return vec2(a.x o b.x, a.y o b.y); } \\
__GK_VF vec2 operator o(vec2 a, float b) { return vec2(a.x o b, a.y o b); } \\
__GK_VF vec2 operator o(float a, vec2 b) { return vec2(a o b.x, a o b.y); } \\
__GK_VF vec2& operator o##=(vec2& a, vec2 b) { a = a o b; return a; } \\
__GK_VF vec2& operator o##=(vec2& a, float b) { a = a o b; return a; } \\
__GK_VF vec3 operator o(vec3 a, vec3 b) { return vec3(a.x o b.x, a.y o b.y, a.z o b.z); } \\
__GK_VF vec3 operator o(vec3 a, float b) { return vec3(a.x o b, a.y o b, a.z o b); } \\
__GK_VF vec3 operator o(float a, vec3 b) { return vec3(a o b.x, a o b.y, a o b.z); } \\
__GK_VF vec3& operator o##=(vec3& a, vec3 b) { a = a o b; return a; } \\
__GK_VF vec3& operator o##=(vec3& a, float b) { a = a o b; return a; } \\
__GK_VF vec4 operator o(vec4 a, vec4 b) { return vec4(a.x o b.x, a.y o b.y, a.z o b.z, a.w o b.w); } \\
__GK_VF vec4 operator o(vec4 a, float b) { return vec4(a.x o b, a.y o b, a.z o b, a.w o b); } \\
__GK_VF vec4 operator o(float a, vec4 b) { return vec4(a o b.x, a o b.y, a o b.z, a o b.w); } \\
__GK_VF vec4& operator o##=(vec4& a, vec4 b) { a = a o b; return a; } \\
__GK_VF vec4& operator o##=(vec4& a, float b) { a = a o b; return a; }
__GK_VOP(+) __GK_VOP(-) __GK_VOP(*) __GK_VOP(/)
#undef __GK_VOP
__GK_VF vec2 operator-(vec2 a) { return vec2(-a.x, -a.y); }
__GK_VF vec3 operator-(vec3 a) { return vec3(-a.x, -a.y, -a.z); }
__GK_VF vec4 operator-(vec4 a) { return vec4(-a.x, -a.y, -a.z, -a.w); }
__GK_VF float dot(vec2 a, vec2 b) { return a.x * b.x + a.y * b.y; }
__GK_VF float dot(vec3 a, vec3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
__GK_VF float dot(vec4 a, vec4 b) { return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w; }
__GK_VF vec3 cross(vec3 a, vec3 b) { return vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x); }
__GK_VF vec3 reflect(vec3 d, vec3 n) { return d - n * (2.0f * dot(d, n)); }
__GK_VF float clamp(float x, float lo, float hi) { return fminf(fmaxf(x, lo), hi); }
__GK_VF float mix(float a, float b, float t) { return a + (b - a) * t; }
#define __GK_VFN(V, e) \\
__GK_VF float length(V a) { return sqrtf(dot(a, a)); } \\
__GK_VF V normalize(V a) { return a * (1.0f / sqrtf(dot(a, a))); } \\
__GK_VF V mix(V a, V b, float t) { return a + (b - a) * t; } \\
__GK_VF V mix(V a, V b, V t) { return a + (b - a) * t; }
__GK_VFN(vec2, 0) __GK_VFN(vec3, 0) __GK_VFN(vec4, 0)
#undef __GK_VFN
__GK_VF vec2 fminf(vec2 a, vec2 b) { return vec2(fminf(a.x, b.x), fminf(a.y, b.y)); }
__GK_VF vec2 fmaxf(vec2 a, vec2 b) { return vec2(fmaxf(a.x, b.x), fmaxf(a.y, b.y)); }
__GK_VF vec3 fminf(vec3 a, vec3 b) { return vec3(fminf(a.x, b.x), fminf(a.y, b.y), fminf(a.z, b.z)); }
__GK_VF vec3 fmaxf(vec3 a, vec3 b) { return vec3(fmaxf(a.x, b.x), fmaxf(a.y, b.y), fmaxf(a.z, b.z)); }
__GK_VF vec4 fminf(vec4 a, vec4 b) { return vec4(fminf(a.x, b.x), fminf(a.y, b.y), fminf(a.z, b.z), fminf(a.w, b.w)); }
__GK_VF vec4 fmaxf(vec4 a, vec4 b) { return vec4(fmaxf(a.x, b.x), fmaxf(a.y, b.y), fmaxf(a.z, b.z), fmaxf(a.w, b.w)); }
__GK_VF vec4 __gk_ldv4(const float* p, long long n, long long i) { vec4 v; __GK_LD4W(p, n, i, v.x, v.y, v.z, v.w); return v; }
#endif
#endif
`
}

@ __gkc_wants_vec s body → b {
    : [s words [s | `vec2` `vec3` `vec4` `FN` `LDV4` `AS_FLOAT` `AS_UINT` `CLZ` `POPC` `clamp` `mix`]
    ~ w words { ? >= ( nurl_str_find body w ) 0 { ^ T } {} }
    ^ F
}

// The declaration, LD and ST of each per-thread array (`lcn` names, `lct`
// types 0 double / 1 float / 2 long long, `lcz` sizes).
@ __gkc_local_src inout String src ( Vec String ) lcn ( Vec i ) lct ( Vec i ) lcz → v {
    : ~ i k 0
    ~ < k ( vec_len [String] lcn ) {
        : s nm ( string_data ( vec_at [String] lcn k ) )
        : i dt ( vec_at [i] lct k )
        : i z ( vec_at [i] lcz k )
        // (a cache line's alignment: the host compiler then reads and
        // writes the array with aligned vector moves, and no access
        // splits a line — with the array's place left to the stack, a
        // thread whose frame put it 16 bytes off ran a tiled matmul 1.2–1.5x
        // slower)
        ( string_push_str src `#undef __GK_LC_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LC_` ) ( string_push_str src nm )
        ( string_push_char src 32 ) ( string_push_str src ( __gkc_dty dt ) ) ( string_push_str src ` __gk_lc_` ) ( string_push_str src nm )
        ( string_push_char src 91 ) ( string_push_int src z ) ( string_push_char src 93 )
        ( string_push_str src ? >= * z ? == dt 1 4 8 32 ` __attribute__((aligned(64))) = {}\n` ` = {}\n` )
        ( string_push_str src `#undef __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `(i) ` )
        ( string_push_str src ( __gkc_dld dt T ) ) ( string_push_str src `(__gk_lc_` ) ( string_push_str src nm ) ( string_push_str src `, ` ) ( string_push_int src z ) ( string_push_str src `, (long long)(i))\n` )
        ( string_push_str src `#undef __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `(i, v) ` )
        ( string_push_str src ( __gkc_dst dt T ) ) ( string_push_str src `(__gk_lc_` ) ( string_push_str src nm ) ( string_push_str src `, ` ) ( string_push_int src z ) ( string_push_str src `, (long long)(i), (v))\n` )
        = k + k 1
    }
}

// The per-thread arrays of `toks` into lcn / lct / lcz, and their names
// onto what LD / ST may take (`bufs`, `outs`): "" or why not.
@ __gkc_add_locals ( Vec String ) toks inout ( Vec String ) lcn inout ( Vec i ) lct inout ( Vec i ) lcz inout String bufs inout String outs → String {
    : String e ( __gkc_locals toks lcn lct lcz )
    ? > ( string_len e ) 0 { ^ e } {}
    : ~ i k 0
    ~ < k ( vec_len [String] lcn ) {
        : s ln ( string_data ( vec_at [String] lcn k ) )
        ? ( __gkc_word_in ( string_data bufs ) ln ) { ^ ( __gkc_why `an array named like a binding or another array` ln ) } {}
        ( string_push_char bufs 32 ) ( string_push_str bufs ln )
        ( string_push_char outs 32 ) ( string_push_str outs ln )
        = k + k 1
    }
    ^ ( string_new )
}

// Does every buffer of the launch (lengths in `lens`, -1 for a scalar) fit
// the 32-bit loads: 1 to 2^32 - 1 elements? (An empty one keeps the 64-bit
// load, whose clamp tests for it.)
@ __gkc_narrow ( Vec i ) lens → b {
    : ~ i k 0
    ~ < k ( vec_len [i] lens ) {
        : i ln ( vec_at [i] lens k )
        ? | == ln 0 > ln 4294967295 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The full source: the per-buffer accessors, then the kernel around `body`.
// (On the host a load's check is a branch the CPU predicts, its
// out-of-range side a cold call — no select the compiler could fold it
// into: a select would sit on every dependent load chain, a tree walk's,
// as a predicted branch does not. On a GPU the select is the cheap form.)
@ __gkc_source GkCall c ( Vec i ) grp s kname s body b narrow ( Vec String ) lcn ( Vec i ) lct ( Vec i ) lcz ( Vec String ) wn ( Vec String ) wb ( Vec i ) wd → String {
    : ~ String src ( string_from ( __gkc_header ) )
    ? ( __gkc_wants_vec body ) { ( string_push_str src ( __gkc_vec_header ) ) } {}
    : i nb ( vec_len [String] . c names )
    : ~ i k 0
    ~ < k nb {
        : s nm ( string_data ( vec_at [String] . c names k ) )
        : i kd ( vec_at [i] . c kinds k )
        : String ks ( string_from ( nurl_str_int k ) )
        : String gs ( string_from ( nurl_str_int ( vec_at [i] grp k ) ) )
        ? | < kd 4 > kd 5 {
            ( string_push_str src `#undef __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LD_` ) ( string_push_str src nm )
            ( string_push_str src ? ( __gkc_isf kd ) `(i) __gk_ldd` `(i) __gk_ldl` )
            ( string_push_str src ? narrow `32(__gk_p` `(__gk_p` )
            ( string_push_str src ( string_data ks ) ) ( string_push_str src `, __gk_n` ) ( string_push_str src ( string_data gs ) )
            ( string_push_str src `, (long long)(i))\n` )
            ? | | == kd 1 == kd 3 | == kd 10 == kd 11 {
                ( string_push_str src `#undef __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_ST_` ) ( string_push_str src nm )
                ( string_push_str src ? ( __gkc_isf kd ) `(i, v) __gk_std(__gk_p` `(i, v) __gk_stl(__gk_p` )
                ( string_push_str src ( string_data ks ) ) ( string_push_str src `, __gk_n` ) ( string_push_str src ( string_data gs ) )
                ( string_push_str src `, (long long)(i), (v))\n` )
            } {}
        } {}
        = k + k 1
    }
    ( __gkc_local_src src lcn lct lcz )
    ( __gkc_window_src src c wn wb wd )
    ( string_push_str src `extern "C" __global__ void ` ) ( string_push_str src kname ) ( string_push_char src 40 )
    = k 0
    ~ < k nb {
        : s nm ( string_data ( vec_at [String] . c names k ) )
        : i kd ( vec_at [i] . c kinds k )
        : String ks ( string_from ( nurl_str_int k ) )
        ? | < kd 4 > kd 5 {
            ( string_push_str src ? | | == kd 0 == kd 2 | == kd 6 == kd 7 `const ` `` )
            ( string_push_str src ( __gkc_ty kd ) ) ( string_push_str src `* __gk_p` ) ( string_push_str src ( string_data ks ) )
            ( string_push_str src `, long long __gk_n` ) ( string_push_str src ( string_data ks ) )
        } {
            ( string_push_str src ? == kd 4 `long long ` `double ` ) ( string_push_str src nm )
        }
        ( string_push_str src `, ` )
        = k + k 1
    }
    ( string_push_str src `long long __gk_nt) {
long long gid = (long long)blockIdx.x * blockDim.x + threadIdx.x;
if (gid >= __gk_nt) return;
long long nthreads = __gk_nt;
(void)nthreads;
{
` )
    ( string_push_str src body )
    ( string_push_str src `
}
}
` )
    ^ src
}

// Check `body`, build the kernel `kname` around it and run `nthreads`
// threads of it (`block` per block) over `c`'s bindings. An output starts
// on the device as the Vec it was bound with and is copied back into `c`
// (gk_call_take_f / _i): an element the kernel does not write keeps its
// value — never what the device memory held before. F — nothing launched — when
// the body is outside the subset (gk_checked_error says why) or a binding
// is malformed; F as well on a device error.
// SAFETY: the kernel was built from a checked body for these very bindings,
// every access of its own against the length it is launched with, and the
// arguments are the bindings' own views, good until gk_run has returned. Its
// name is its key's own.
unsafe @ gk_run_checked GpuKit kit inout GkCall c s kname s body i nthreads i block → b {
    : ( Arc GkcBuilt ) hit ( __gkc_host_build c kname body nthreads block )
    : GkcBuilt hb ( arc_get [GkcBuilt] hit )
    ? == 0 ( string_len . hb src ) { ^ F } {}
    // A load past the end reads an element of its buffer (the check keeps
    // the load itself unconditional), so an empty buffer is bound as one
    // zero element — its length still 0, so nothing is stored into it.
    : ( Vec i ) one ( vec_zeroed [i] 1 )
    : ( Vec GkArg ) call ( __gkc_host_args c nthreads ( slice_from_vec [i] one ) )
    ? == nthreads 0 { ^ T } {}
    ^ ( gk_run kit ( string_data . hb src ) ( string_data . hb ename ) ( gk_grid nthreads block ) block call )
}

// The kernel of a launch over host bindings, checked and built (or found
// built); none, gk_checked_error saying why, when it is refused.
// SAFETY: `m` holds source only from __gkc_host_check, built from a body that
// __gkc_check has passed for the bindings in its key.
unsafe @ __gkc_host_build inout GkCall c s kname s body i nthreads i block → ( Arc GkcBuilt ) {
    : ~ GkcMade m ( __gkc_unmade )
    : ( Arc GkcBuilt ) hit ( __gkc_host_check c kname body nthreads block m )
    ? == 0 ( string_len . m src ) { ^ hit } {}
    ^ ( __gkc_store . m idx ( arc_new [GkcBuilt] @ GkcBuilt { ( string_clone . m key ) ( string_clone . m src ) ( string_clone . m ename ) . m shfl } ) )
}

// The kernel found; none when it is refused, or when it was built now (`m`).
@ __gkc_host_check inout GkCall c s kname s body i nthreads i block inout GkcMade m → ( Arc GkcBuilt ) {
    = . c err ( string_new )
    ? | < nthreads 0 < block 1 { = . c err ( __gkc_why `thread count` `` ) ^ ( __gkc_none ) } {}
    : ~ String bufs ( string_new )
    : ~ String outs ( string_new )
    // the cache key: the name, every binding's name and kind, the body
    ? ( __gkc_ident kname ) {} { = . c err ( __gkc_why `kernel name` kname ) ^ ( __gkc_none ) }
    : ~ String key ( string_from kname )
    : i nb ( vec_len [String] . c names )
    : ~ i k 0
    ~ < k nb {
        : s nm ( string_data ( vec_at [String] . c names k ) )
        : i kd ( vec_at [i] . c kinds k )
        ( string_push_char key 1 ) ( string_push_str key nm ) ( string_push_char key + 48 kd )
        ? | < kd 4 > kd 5 { ( string_push_char bufs 32 ) ( string_push_str bufs nm ) } {}
        ? | | == kd 1 == kd 3 | == kd 10 == kd 11 { ( string_push_char outs 32 ) ( string_push_str outs nm ) } {}
        = k + k 1
    }
    // (…and which buffers share a length: __gkc_groups, and whether the
    // loads are the 32-bit ones.)
    : ( Vec i ) grp ( __gkc_groups c )
    : ~ ( Vec i ) lens ( vec_new [i] )
    = k 0
    ~ < k nb { ( vec_push [i] lens ( __gkc_blen c k ) ) = k + k 1 }
    : b narrow ( __gkc_narrow lens )
    ( string_push_char key ? narrow 110 119 )
    = k 0
    ~ < k nb { ( string_push_char key 3 ) ( string_push_str key ( nurl_str_int ( vec_at [i] grp k ) ) ) = k + k 1 }
    ( string_push_char key 2 ) ( string_push_str key body )
    : ~ i idx -1
    : ~ ( Arc GkcBuilt ) hit ( __gkc_lookup ( string_data key ) idx )
    ? == 0 ( string_len . ( arc_get [GkcBuilt] hit ) src ) {
        // (Checked once: the key holds the name, so a hit had it checked.)
        ? ( __gkc_name_ok kname ) {} { = . c err ( __gkc_why `kernel name` kname ) ^ ( __gkc_none ) }
        = k 0
        ~ < k nb {
            : s nm ( string_data ( vec_at [String] . c names k ) )
            ? ( __gkc_name_ok nm ) {} { = . c err ( __gkc_why `binding name` nm ) ^ ( __gkc_none ) }
            ? >= ( vec_at [i] . c kinds k ) 8 { ? | == ( vec_at [i] . c kinds k ) 10 == ( vec_at [i] . c kinds k ) 11 {} { = . c err ( __gkc_why `a device buffer is launched by gk_run_checked_dev` nm ) ^ ( __gkc_none ) } } {}
            = k + k 1
        }
        // windows look into the Vec and view buffers as into device ones
        : ~ String hdevs ( string_new )
        = k 0
        ~ < k nb {
            : i kd ( vec_at [i] . c kinds k )
            ? | < kd 4 > kd 5 { ( string_push_char hdevs 32 ) ( string_push_str hdevs ( string_data ( vec_at [String] . c names k ) ) ) } {}
            = k + k 1
        }
        : ( Vec String ) toks ( __gkc_toks body )
        : ~ ( Vec String ) lcn ( vec_new [String] )
        : ~ ( Vec i ) lct ( vec_new [i] )
        : ~ ( Vec i ) lcz ( vec_new [i] )
        = . c err ( __gkc_add_locals toks lcn lct lcz bufs outs )
        ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        : ~ ( Vec String ) wn ( vec_new [String] )
        : ~ ( Vec String ) wb ( vec_new [String] )
        : ~ ( Vec i ) wd ( vec_new [i] )
        = . c err ( __gkc_windows toks ( string_data hdevs ) ( string_data bufs ) wn wb wd )
        ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        : ~ String w2s ( string_new )
        : ~ String w3s ( string_new )
        = k 0
        ~ < k ( vec_len [String] wn ) {
            ( string_push_char bufs 32 ) ( string_push_str bufs ( string_data ( vec_at [String] wn k ) ) )
            ? ( __gkc_word_in ( string_data outs ) ( string_data ( vec_at [String] wb k ) ) ) { ( string_push_char outs 32 ) ( string_push_str outs ( string_data ( vec_at [String] wn k ) ) ) } {}
            ? == 2 ( vec_at [i] wd k ) { ( string_push_char w2s 32 ) ( string_push_str w2s ( string_data ( vec_at [String] wn k ) ) ) } {}
            ? == 3 ( vec_at [i] wd k ) { ( string_push_char w3s 32 ) ( string_push_str w3s ( string_data ( vec_at [String] wn k ) ) ) } {}
            = k + k 1
        }
        : ~ ( Vec i ) inits ( vec_new [i] )
        = . c err ( __gkc_check body ( string_data bufs ) ( string_data outs ) `` `` `` ( string_data w2s ) ( string_data w3s ) inits )
        ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        ? ( __gkc_coop toks ) { = . c err ( __gkc_why `SYNC(), SHARED_* and SHFL_* need a block launch (gk_run_checked_dev)` `` ) ^ ( __gkc_none ) } {}
        ? < idx 0 { = idx ( __gkc_reserve ( string_data key ) kname ) } {}
        : String en ( __gkc_entry idx )
        : String b2 ( __gkc_with_inits body inits )
        : String nsrc ( __gkc_source c grp ( string_data en ) ( string_data b2 ) narrow lcn lct lcz wn wb wd )
        = m @ GkcMade { idx key nsrc en F }
    } {}
    ^ hit
}

// Every buffer with its own length, the scalars as given, the thread count: the
// kernel's parameters in order. (`one`: what an empty buffer is bound as.)
@ __gkc_host_args GkCall c i nthreads ( Slice i ) one → ( Vec GkArg ) {
    : ( Vec GkArg ) call ( vec_new [GkArg] )
    : ~ i k 0
    ~ < k ( vec_len [String] . c names ) {
        : i kd ( vec_at [i] . c kinds k )
        : i sl ( vec_at [i] . c slots k )
        ? | == kd 4 == kd 5 { ( vec_push [GkArg] call ( gk_i64 sl ) ) } {
            // (an output is in/out: it goes up as it is and comes back after the
            // launch, so what the kernel does not write keeps its value)
            : i way ? | | == kd 1 == kd 3 | == kd 10 == kd 11 3 0
            : ( Slice u ) sv ( __gkc_host_bytes c kd sl )
            : i ln / ( slice_len [u] sv ) 8
            ( vec_push [GkArg] call ? == ln 0 ( _gk_arg 0 ( gpu_bytes_i one ) ) ( _gk_arg way sv ) )
            ( vec_push [GkArg] call ( gk_i64 ln ) )
        }
        = k + k 1
    }
    ( vec_push [GkArg] call ( gk_i64 nthreads ) )
    ^ call
}

// The bytes of a host binding.
@ __gkc_host_bytes GkCall c i kd i sl → ( Slice u ) {
    ? | == kd 0 == kd 1 { ^ ( gpu_bytes_f ( slice_from_vec [f] ( vec_at [( Vec f )] . c fv sl ) ) ) } {}
    ? | == kd 2 == kd 3 { ^ ( gpu_bytes_i ( slice_from_vec [i] ( vec_at [( Vec i )] . c iv sl ) ) ) } {}
    ? == kd 6 { ^ ( gpu_bytes_f ( vec_at [( Slice f )] . c fs sl ) ) } {}
    ? == kd 7 { ^ ( gpu_bytes_i ( vec_at [( Slice i )] . c is sl ) ) } {}
    ? == kd 10 { ^ ( gpu_bytes_f ( vec_at [( Slice f )] . c ofs sl ) ) } {}
    ? == kd 11 { ^ ( gpu_bytes_i ( vec_at [( Slice i )] . c ois sl ) ) } {}
    ^ ( slice_empty [u] )
}

// ── Block launches: device buffers, SYNC() and shared arrays ──────────
//
// gk_run_checked_dev launches `nblocks` blocks of `block` threads over
// device buffers (gk_call_dev / gk_call_dev_in) and scalars. The body also
// sees `tid` (the thread within its block), `bid` (the block), `bdim`,
// `nblocks`, `gid` and `nthreads`, and may use
//
//     SYNC()                 every thread of the block waits for the rest
//     SHARED_D(name, N);     N doubles shared by the block (SHARED_F: floats,
//                            SHARED_L: long longs), zeroed when the block
//                            starts, reached through LD / ST like a buffer
//                            or through a window into it (48 KB a block)
//
// A barrier some threads of a block skip is undefined behaviour on a GPU,
// so SYNC() is accepted only where every thread of the block provably
// gets to it: each `if` / `for` / `while` around it decides by values the
// whole block shares — scalars, `bid`, `bdim`, `nblocks`, numbers, loads
// from buffers the kernel only reads at such indices, and locals only ever
// given such values (worked out to a fixpoint). `tid`, `gid` and anything
// read from a written buffer or a shared array are per thread. A body
// with SYNC() or a shared array has no `return`, `break`, `continue`,
// `switch` or `do`, braces every `if` / `for` / `while` / `else` body, and
// declares its shared arrays at its own top level.

// The body's tokens: names and numbers, operators (`<<=` … `+=` `==` as
// one), comments dropped.
@ __gkc_toks s body → ( Vec String ) {
    : ( Slice u ) b ( slice_of_str body )
    : i n ( slice_len [u] b )
    : ~ ( Vec String ) t ( vec_new [String] )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte b k )
        ? <= c 32 { = k + k 1 continue } {}
        ? & == c 47 < + k 1 n {
            : i d ( slice_byte b + k 1 )
            ? == d 47 { ~ & < k n != ( slice_byte b k ) 10 { = k + k 1 } continue } {}
            ? == d 42 {
                = k + k 2
                ~ & < + k 1 n ! & == ( slice_byte b k ) 42 == ( slice_byte b + k 1 ) 47 { = k + k 1 }
                = k + k 2
                continue
            } {}
        } {}
        : i s0 k
        ? | ( __gkc_alpha c ) ( __gkc_digit c ) {
            : b num ( __gkc_digit c )
            ~ & < k n | | ( __gkc_alpha ( slice_byte b k ) ) ( __gkc_digit ( slice_byte b k ) ) & num | == ( slice_byte b k ) 46 & | == ( slice_byte b k ) 43 == ( slice_byte b k ) 45 | == ( slice_byte b - k 1 ) 101 == ( slice_byte b - k 1 ) 69 { = k + k 1 }
            ( vec_push [String] t ( __gkc_sub b s0 k ) )
            continue
        } {}
        : ~ i len 1
        ? < + k 2 n {
            : String w3 ( __gkc_sub b k + k 3 )
            ? ( __gkc_word_in `<<= >>=` ( string_data w3 ) ) { = len 3 } {}
        } {}
        ? & == len 1 < + k 1 n {
            : String w2 ( __gkc_sub b k + k 2 )
            ? ( __gkc_word_in `== != <= >= && || ++ -- += -= *= /= %= &= |= ^= << >>` ( string_data w2 ) ) { = len 2 } {}
        } {}
        ( vec_push [String] t ( __gkc_sub b k + k len ) )
        = k + k len
    }
    ^ t
}

// Token `k` ("" past the end).
@ __gkc_ti ( Vec String ) t i k → s {
    ? & >= k 0 < k ( vec_len [String] t ) { ^ ( string_data ( vec_at [String] t k ) ) } {}
    ^ ``
}

@ __gkc_isid s w → b {
    : ( Slice u ) wv ( slice_of_str w )
    ^ & > ( slice_len [u] wv ) 0 ( __gkc_alpha ( slice_byte wv 0 ) )
}

// Does the body cooperate within a block (SYNC(), a shared array or a warp
// shuffle)?
@ __gkc_coop ( Vec String ) t → b {
    : i n ( vec_len [String] t )
    : ~ i k 0
    ~ < k n {
        ? ( __gkc_word_in `SYNC SHARED_D SHARED_F SHARED_L SHFL_DOWN SHFL_XOR MMA16816 IMMA16832 IMMA16816` ( __gkc_ti t k ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// Does the body use a warp shuffle? (The launch's blocks are then whole
// warps: a shuffle reads the other 31 lanes of its warp, so all 32 exist.)
@ __gkc_shfl ( Vec String ) t → b {
    : i n ( vec_len [String] t )
    : ~ i k 0
    ~ < k n {
        ? ( __gkc_word_in `SHFL_DOWN SHFL_XOR MMA16816 IMMA16832 IMMA16816` ( __gkc_ti t k ) ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The `)` that closes the `(` at `open`.
@ __gkc_close ( Vec String ) t i open → i {
    : i n ( vec_len [String] t )
    : ~ i d 0
    : ~ i k open
    ~ < k n {
        : s w ( __gkc_ti t k )
        ? ( __gkc_eq w `(` ) { = d + d 1 } {}
        ? ( __gkc_eq w `)` ) { = d - d 1 ? == d 0 { ^ k } {} } {}
        = k + k 1
    }
    ^ n
}

// The first `;` in [lo, hi) outside parentheses (hi when none).
@ __gkc_semi ( Vec String ) t i lo i hi → i {
    : ~ i d 0
    : ~ i k lo
    ~ < k hi {
        : s w ( __gkc_ti t k )
        ? ( __gkc_eq w `(` ) { = d + d 1 } {}
        ? ( __gkc_eq w `)` ) { = d - d 1 } {}
        ? & == d 0 ( __gkc_eq w `;` ) { ^ k } {}
        = k + k 1
    }
    ^ hi
}

// Where the value assigned at `lo` ends: a `;` or `,` at its own depth, or
// a `)` closing past it.
@ __gkc_expr_end ( Vec String ) t i lo → i {
    : i n ( vec_len [String] t )
    : ~ i d 0
    : ~ i k lo
    ~ < k n {
        : s w ( __gkc_ti t k )
        ? ( __gkc_eq w `(` ) { = d + d 1 } {}
        ? ( __gkc_eq w `)` ) { ? == d 0 { ^ k } {} = d - d 1 } {}
        ? & == d 0 | ( __gkc_eq w `;` ) ( __gkc_eq w `,` ) { ^ k } {}
        = k + k 1
    }
    ^ n
}

// The uniformity walk works on ids: every identifier of the body interned
// once, with per-name flags — per thread, a written buffer, a name a value
// can be given to (not a type, not a callable) — so the question it asks
// of every token in every round is a lookup, not a search of a name list.
: GkcU {
    ( Vec i ) id  // per token: its identifier's id, -1 for anything else
    ( Vec i ) var  // per id: 1 when it can name a variable
    ( Vec i ) per  // per id: 1 when per thread
    ( Vec i ) wr  // per id: 1 when a buffer the kernel writes
    ( Vec i ) kd  // per token: 1 if, 2 while, 3 for, 4 else, 5 {, 6 }, 7 a block-wide op, 8 LD, 0 other
    ( Vec i ) asg  // per token: 1 an assignment operator follows, 2 a ++ / -- beside it
    ( Vec i ) e1  // per token: if / while / for — its ) ; an assignment — its value's end
    ( Vec i ) e2  // per token: for — its first ;
    ( Vec i ) e3  // per token: for — its second ;
}

@ __gkc_u_new ( Vec String ) t s nu s writable → GkcU {
    : i n ( vec_len [String] t )
    : ~ ( HashMap String i ) ix ( map_new [String i] )
    : ~ ( Vec String ) names ( vec_new [String] )
    : ~ ( Vec i ) ids ( vec_with_cap [i] n )
    : ~ i k 0
    ~ < k n {
        : s w ( __gkc_ti t k )
        : ~ i id -1
        ? ( __gkc_isid w ) {
            = id ?? ( map_get_with [String i s] ix w \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } ) { T v → v F → -1 }
            ? < id 0 {
                = id ( vec_len [String] names )
                ( vec_push [String] names ( string_from w ) )
                : ?i _o ( map_set [String i] ix ( string_from w ) id \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
            } {}
        } {}
        ( vec_push [i] ids id )
        = k + k 1
    }
    : ~ ( Vec i ) kd ( vec_with_cap [i] n )
    : ~ ( Vec i ) asg ( vec_with_cap [i] n )
    : ~ ( Vec i ) e1 ( vec_with_cap [i] n )
    : ~ ( Vec i ) e2 ( vec_with_cap [i] n )
    : ~ ( Vec i ) e3 ( vec_with_cap [i] n )
    = k 0
    ~ < k n {
        : s w ( __gkc_ti t k )
        : ~ i c 0
        ? ( __gkc_eq w `if` ) { = c 1 } {}
        ? ( __gkc_eq w `while` ) { = c 2 } {}
        ? ( __gkc_eq w `for` ) { = c 3 } {}
        ? ( __gkc_eq w `else` ) { = c 4 } {}
        ? ( __gkc_eq w `{` ) { = c 5 } {}
        ? ( __gkc_eq w `}` ) { = c 6 } {}
        ? ( __gkc_word_in `SYNC SHARED_D SHARED_F SHARED_L SHFL_DOWN SHFL_XOR MMA16816 IMMA16832 IMMA16816` w ) { = c 7 } {}
        ? ( __gkc_eq w `LD` ) { = c 8 } {}
        : s nx ( __gkc_ti t + k 1 )
        : ~ i a 0
        ? ( __gkc_word_in `= += -= *= /= %= &= |= ^= <<= >>=` nx ) { = a 1 } {
            ? | ( __gkc_word_in `++ --` nx ) ( __gkc_word_in `++ --` ( __gkc_ti t - k 1 ) ) { = a 2 } {}
        }
        : ~ i x1 0
        : ~ i x2 0
        : ~ i x3 0
        ? & >= c 1 <= c 3 { = x1 ( __gkc_close t + k 1 ) } {}
        ? == c 3 { = x2 ( __gkc_semi t + k 2 x1 ) = x3 ( __gkc_semi t + x2 1 x1 ) } {}
        ? & & == a 1 == c 0 >= ( vec_at [i] ids k ) 0 { = x1 ( __gkc_expr_end t + k 2 ) } {}
        ( vec_push [i] kd c ) ( vec_push [i] asg a ) ( vec_push [i] e1 x1 ) ( vec_push [i] e2 x2 ) ( vec_push [i] e3 x3 )
        = k + k 1
    }
    : i m ( vec_len [String] names )
    : ~ ( Vec i ) var ( vec_with_cap [i] m )
    : ~ ( Vec i ) per ( vec_with_cap [i] m )
    : ~ ( Vec i ) wr ( vec_with_cap [i] m )
    = k 0
    ~ < k m {
        : s w ( string_data ( vec_at [String] names k ) )
        ( vec_push [i] var ? | ( __gkc_type w ) ( __gkc_callable w ) 0 1 )
        ( vec_push [i] per ? ( __gkc_word_in nu w ) 1 0 )
        ( vec_push [i] wr ? ( __gkc_word_in writable w ) 1 0 )
        = k + k 1
    }
    ^ @ GkcU { ids var per wr kd asg e1 e2 e3 }
}

@ __gkc_u_idat GkcU u i k → i { ^ ?? ( vec_get [i] . u id k ) { T v → v F → -1 } }

@ __gkc_u_kat GkcU u i k → i { ^ ?? ( vec_get [i] . u kd k ) { T v → v F → 0 } }

// Is [lo, hi) the same for every thread of a block: no per-thread name in
// it, no load from a buffer the kernel writes?
@ __gkc_uni ( Vec String ) t i lo i hi GkcU u → b {
    : ~ i k lo
    ~ < k hi {
        : i id ( __gkc_u_idat u k )
        ? & >= id 0 == 1 ( vec_at [i] . u per id ) { ^ F } {}
        ? == 8 ( vec_at [i] . u kd k ) {
            : i i2 ( __gkc_u_idat u + k 2 )
            ? & >= i2 0 == 1 ( vec_at [i] . u wr i2 ) { ^ F } {}
        } {}
        = k + k 1
    }
    ^ T
}

// The name at `k`, given a value there (`x = …`, `x += …`, `x++`): it is
// per thread from now on unless every thread runs the assignment (`ctx`)
// and computes the same value. T when a name became per thread.
@ __gkc_assign_at ( Vec String ) t i k b ctx inout GkcU u → b {
    : i id ( __gkc_u_idat u k )
    ? < id 0 { ^ F } {}
    ? == 0 ( vec_at [i] . u var id ) { ^ F } {}
    ? == 1 ( vec_at [i] . u per id ) { ^ F } {}
    : i a ( vec_at [i] . u asg k )
    : ~ b per F
    ? == a 1 { = per | ! ctx ! ( __gkc_uni t + k 2 ( vec_at [i] . u e1 k ) u ) } {}
    ? == a 2 { = per ! ctx } {}
    ? per { ( vec_put [i] . u per id 1 ) ^ T } {}
    ^ F
}

// (The call comes first in `= ch | ( … ) ch`: `|` does not ask its right side
// once the left is T, and the assignments after the first change would wait
// for the next walk, one name per walk.)
@ __gkc_assigns ( Vec String ) t i lo i hi b ctx inout GkcU u → b {
    : ~ b ch F
    : ~ i k lo
    ~ < k hi { = ch | ( __gkc_assign_at t k ctx u ) ch = k + k 1 }
    ^ ch
}

// One walk over a cooperative body: T when a name became per thread. With
// `final`, `err` gets the reason a SYNC() sits where the threads of a
// block may part ("" when none does).
@ __gkc_uwalk ( Vec String ) t inout GkcU u b final inout String err → b {
    : i n ( vec_len [String] t )
    : ~ ( Vec i ) fu ( vec_new [i] )  // per open brace: 1 when the whole block runs it
    : ~ ( Vec i ) fif ( vec_new [i] )  // per open brace: 1 for an if's body
    : ~ i nbad 0  // open braces only some threads enter
    : ~ i pend -1  // what the next `{` is: -1 a plain block, else 1 / 0
    : ~ i pendif 0
    : ~ i lastif -1  // the if whose body just closed: 1 / 0, -1 none
    : ~ i elseu 1  // an `else if`: whether the else side is block-wide
    : ~ b ch F
    : ~ i k 0
    ~ < k n {
        : i kk ( vec_at [i] . u kd k )
        : b ctx == nbad 0
        ? | == kk 1 == kk 2 {
            : i he ( vec_at [i] . u e1 k )
            : b hc & ctx == elseu 1
            = ch | ( __gkc_assigns t + k 2 he hc u ) ch
            : b cu & == elseu 1 ( __gkc_uni t + k 2 he u )
            = pend ? cu 1 0
            = pendif ? == kk 1 1 0
            = elseu 1
            = k + he 1
            continue
        } {}
        ? == kk 3 {
            : i he ( vec_at [i] . u e1 k )
            : i s1 ( vec_at [i] . u e2 k )
            : i s2 ( vec_at [i] . u e3 k )
            = ch | ( __gkc_assigns t + k 2 s1 ctx u ) ch
            : b cu ( __gkc_uni t + s1 1 s2 u )
            = ch | ( __gkc_assigns t + s2 1 he & ctx cu u ) ch
            = pend ? cu 1 0
            = pendif 0
            = k + he 1
            continue
        } {}
        ? == kk 4 {
            ? == 1 ( __gkc_u_kat u + k 1 ) { = elseu ? == lastif 1 1 0 } { = pend ? == lastif 1 1 0 = pendif 0 }
            = k + k 1
            continue
        } {}
        ? == kk 5 {
            : i uu ? < pend 0 1 pend
            ( vec_push [i] fu uu )
            ( vec_push [i] fif pendif )
            ? == uu 0 { = nbad + nbad 1 } {}
            = pend -1
            = pendif 0
            = k + k 1
            continue
        } {}
        ? == kk 6 {
            : i m ( vec_len [i] fu )
            ? > m 0 {
                : i uu ( vec_at [i] fu - m 1 )
                = lastif ? == ( vec_at [i] fif - m 1 ) 1 uu -1
                ? == uu 0 { = nbad - nbad 1 } {}
                : b _a ( vec_truncate [i] fu - m 1 )
                : b _b ( vec_truncate [i] fif - m 1 )
            } {}
            = k + k 1
            continue
        } {}
        ? & & final ! ctx == kk 7 {
            = err ( __gkc_why `SYNC() (or a shared array or a warp shuffle) where the threads of a block may part: every if / for / while around it must decide the same for the whole block` ( __gkc_ti t k ) )
            ^ F
        } {}
        = ch | ( __gkc_assign_at t k ctx u ) ch
        = k + k 1
    }
    ^ ch
}

// Is every SYNC() of a cooperative body reached by all threads of a block?
// "" when it is, the reason otherwise.
@ __gkc_sync_check ( Vec String ) t s writable → String {
    : i n ( vec_len [String] t )
    : ~ i k 0
    ~ < k n {
        : s w ( __gkc_ti t k )
        ? ( __gkc_word_in `return break continue switch case default do` w ) {
            ^ ( __gkc_why `a kernel with SYNC(), a shared array or a warp shuffle has no return / break / continue / switch / do (threads leaving early would miss a barrier)` w )
        } {}
        // (the walk below follows names: a component given a value, or a
        // helper's captures, would pass it by)
        ? | ( __gkc_eq w `FN` ) & ( __gkc_eq w `.` ) ( __gkc_word_in `x y z w` ( __gkc_ti t + k 1 ) ) {
            ^ ( __gkc_why `a kernel with SYNC(), a shared array or a warp shuffle has no helpers and no components` w )
        } {}
        ? ( __gkc_word_in `if for while` w ) {
            : i he ( __gkc_close t + k 1 )
            ? ( __gkc_eq ( __gkc_ti t + he 1 ) `{` ) {} { ^ ( __gkc_why `a kernel with SYNC() braces every if / for / while body` w ) }
        } {}
        ? & ( __gkc_eq w `else` ) ! | ( __gkc_eq ( __gkc_ti t + k 1 ) `{` ) ( __gkc_eq ( __gkc_ti t + k 1 ) `if` ) {
            ^ ( __gkc_why `a kernel with SYNC() braces every else body` w )
        } {}
        = k + k 1
    }
    // LD4's and the MMAs' last four arguments are assigned: they must be
    // plain names, so the walk below knows exactly what becomes per-thread
    // (a `(c0)` would hide c0 from it)
    = k 0
    ~ < k n {
        : s w4 ( __gkc_ti t k )
        ? & | ( __gkc_word_in `LD4 LDQ` w4 ) ( __gkc_word_in `MMA16816 IMMA16832 IMMA16816` w4 ) ( __gkc_eq ( __gkc_ti t + k 1 ) `(` ) {
            : i cl ( __gkc_close t + k 1 )
            : ~ i j 1
            ~ < j 8 {
                : i at - cl j
                : b named & > at + k 2 ( __gkc_name_tok ( __gkc_ti t at ) )
                ? & named ( __gkc_eq ( __gkc_ti t - at 1 ) `,` ) {} {
                    ^ ( __gkc_why `the last four arguments of LD4 / LDQ / MMA16816 / IMMA16832 / IMMA16816 are plain names (what they assign)` w4 )
                }
                = j + j 2
            }
        } {}
        = k + k 1
    }
    : ~ String nu ( string_from `tid gid` )
    ( string_push_str nu ( string_data ( __gkc_ld4_targets t ) ) )
    ( string_push_str nu ( string_data ( __gkc_window_names t ) ) )
    : ~ String err ( string_new )
    // (a window's loads are per thread, as a written buffer's are)
    : ~ String wr2 ( string_from writable )
    ( string_push_str wr2 ( string_data ( __gkc_window_names t ) ) )
    : ~ GkcU u ( __gkc_u_new t ( string_data nu ) ( string_data wr2 ) )
    // Until a walk marks no name: what a barrier stands under is read from the
    // finished answer only. Every walk but the last marks one, so it ends.
    ~ ( __gkc_uwalk t u F err ) {}
    : b _f ( __gkc_uwalk t u T err )
    ^ err
}

// The shared arrays a cooperative body declares — `SHARED_D(name, N);`
// statements at its own top level, N a number — into names / types (0
// double, 1 float, 2 long long) / sizes. The reason when one is malformed.
@ __gkc_shared ( Vec String ) t inout ( Vec String ) names inout ( Vec i ) tys inout ( Vec i ) sizes → String {
    ^ ( __gkc_arrays t `SHARED_D SHARED_F SHARED_L` 49152 `shared arrays above 49152 bytes per block` names tys sizes )
}

// The per-thread arrays a body declares — `LOCAL_F(name, N);` (LOCAL_D
// doubles, LOCAL_L long longs) at its own top level — the same way. They
// start zeroed; an index the compiler can see (an unrolled loop's) costs
// nothing to check, and the array then lives in registers.
@ __gkc_locals ( Vec String ) t inout ( Vec String ) names inout ( Vec i ) tys inout ( Vec i ) sizes → String {
    ^ ( __gkc_arrays t `LOCAL_D LOCAL_F LOCAL_L` 8192 `per-thread arrays above 8192 bytes` names tys sizes )
}

// The windows a body declares — `WIN(name, buffer, offset, length);` and
// `WINS(name, buffer, offset, length, stride);` statements — into names and
// the buffer each looks into. `devs` names the device buffers a window may
// look into, `taken` every name already in use. The reason when one is
// malformed.
@ __gkc_windows ( Vec String ) t s devs s taken inout ( Vec String ) names inout ( Vec String ) bufs inout ( Vec i ) dims → String {
    : i n ( vec_len [String] t )
    : ~ i k 0
    ~ < k n {
        : s w ( __gkc_ti t k )
        ? | | | ( __gkc_eq w `WIN` ) ( __gkc_eq w `WINS` ) ( __gkc_eq w `WIN2` ) ( __gkc_eq w `WIN3` ) {
            : s pv ( __gkc_ti t - k 1 )
            ? | | == k 0 ( __gkc_eq pv `;` ) | ( __gkc_eq pv `{` ) ( __gkc_eq pv `}` ) {} { ^ ( __gkc_why `a window is declared as a statement` w ) }
            : i cl ( __gkc_close t + k 1 )
            ? & < + cl 1 n ( __gkc_eq ( __gkc_ti t + cl 1 ) `;` ) {} { ^ ( __gkc_why `a window is declared as a statement` w ) }
            : s nm ( __gkc_ti t + k 2 )
            : s bf ( __gkc_ti t + k 4 )
            ? & & ( __gkc_eq ( __gkc_ti t + k 1 ) `(` ) ( __gkc_eq ( __gkc_ti t + k 3 ) `,` ) ( __gkc_eq ( __gkc_ti t + k 5 ) `,` ) {} { ^ ( __gkc_why `WIN(name, buffer, offset, length);` w ) }
            ? ( __gkc_name_ok nm ) {} { ^ ( __gkc_why `window name` nm ) }
            ? ( __gkc_word_in `LD ST LD16 LD32 LD4 LDQ WIN WINS LEN SYNC WIN2 LD2 ST2 ROWS COLS WIN3 LD3 ST3 PLANES` nm ) { ^ ( __gkc_why `window name` nm ) } {}
            ? ( __gkc_word_in taken nm ) { ^ ( __gkc_why `a window named like a binding or an array` nm ) } {}
            : ~ i j 0
            ~ < j ( vec_len [String] names ) { ? ( __gkc_eq ( string_data ( vec_at [String] names j ) ) nm ) { ^ ( __gkc_why `window declared twice` nm ) } {} = j + j 1 }
            ? ( __gkc_word_in devs bf ) {} { ^ ( __gkc_why `a window looks into a device or byte buffer of this call, or a shared array` bf ) }
            ( vec_push [String] names ( string_from nm ) )
            ( vec_push [String] bufs ( string_from bf ) )
            ( vec_push [i] dims ? ( __gkc_eq w `WIN2` ) 2 ? ( __gkc_eq w `WIN3` ) 3 1 )
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// The names of the windows a body declares, space-separated (per thread
// for SYNC's rule: an offset or a length may differ from thread to thread).
@ __gkc_window_names ( Vec String ) t → String {
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [String] t ) {
        ? & | | | ( __gkc_eq ( __gkc_ti t k ) `WIN` ) ( __gkc_eq ( __gkc_ti t k ) `WINS` ) ( __gkc_eq ( __gkc_ti t k ) `WIN2` ) ( __gkc_eq ( __gkc_ti t k ) `WIN3` ) ( __gkc_eq ( __gkc_ti t + k 1 ) `(` ) {
            ( string_push_char o 32 ) ( string_push_str o ( __gkc_ti t + k 2 ) )
        } {}
        = k + k 1
    }
    ^ o
}

@ __gkc_arrays ( Vec String ) t s decl i limit s toobig inout ( Vec String ) names inout ( Vec i ) tys inout ( Vec i ) sizes → String {
    : i n ( vec_len [String] t )
    : ~ i depth 0
    : ~ i bytes 0
    : ~ i k 0
    ~ < k n {
        : s w ( __gkc_ti t k )
        ? | ( __gkc_eq w `{` ) ( __gkc_eq w `(` ) { = depth + depth 1 } {}
        ? | ( __gkc_eq w `}` ) ( __gkc_eq w `)` ) { = depth - depth 1 } {}
        ? ( __gkc_word_in decl w ) {
            : s pv ( __gkc_ti t - k 1 )
            ? & == depth 0 | | == k 0 ( __gkc_eq pv `;` ) ( __gkc_eq pv `}` ) {} { ^ ( __gkc_why `an array is declared as a statement of the body's own top level` w ) }
            : s nm ( __gkc_ti t + k 2 )
            : s sz ( __gkc_ti t + k 4 )
            ? & & ( __gkc_eq ( __gkc_ti t + k 1 ) `(` ) ( __gkc_eq ( __gkc_ti t + k 3 ) `,` ) & ( __gkc_eq ( __gkc_ti t + k 5 ) `)` ) ( __gkc_eq ( __gkc_ti t + k 6 ) `;` ) {} { ^ ( __gkc_why `SHARED_D(name, N);` w ) }
            ? ( __gkc_name_ok nm ) {} { ^ ( __gkc_why `array name` nm ) }
            ? ( __gkc_word_in `LD ST LD16 LD32 LD4 LDQ WIN WINS LEN SYNC` nm ) { ^ ( __gkc_why `array name` nm ) } {}
            : ~ i j 0
            ~ < j ( vec_len [String] names ) { ? ( __gkc_eq ( string_data ( vec_at [String] names j ) ) nm ) { ^ ( __gkc_why `array declared twice` nm ) } {} = j + j 1 }
            : ( Slice u ) zv ( slice_of_str sz )
            : i zl ( slice_len [u] zv )
            ? & > zl 0 < zl 7 {} { ^ ( __gkc_why `an array's size is a number of at most six digits` sz ) }
            : ~ i v 0
            = j 0
            ~ < j zl {
                : i d ( slice_byte zv j )
                ? ( __gkc_digit d ) {} { ^ ( __gkc_why `an array's size is a number` sz ) }
                = v + * v 10 - d 48
                = j + j 1
            }
            ? < v 1 { ^ ( __gkc_why `an array has at least one element` sz ) } {}
            : i ty ? | ( __gkc_eq w `SHARED_D` ) ( __gkc_eq w `LOCAL_D` ) 0 ? | ( __gkc_eq w `SHARED_F` ) ( __gkc_eq w `LOCAL_F` ) 1 2
            = bytes + bytes * v ? == ty 1 4 8
            ? > bytes limit { ^ ( __gkc_why toobig sz ) } {}
            ( vec_push [String] names ( string_from nm ) )
            ( vec_push [i] tys ty )
            ( vec_push [i] sizes v )
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// C type, load and store helpers of a device buffer's dtype (GK_F64,
// GK_F32, GK_I64).
@ __gkc_dty i dt → s { ? == dt 1 { ^ `float` } {} ? == dt 2 { ^ `long long` } {} ^ `double` }

@ __gkc_dld i dt b narrow → s {
    ? narrow { ? == dt 1 { ^ `__gk_ldf32` } {} ? == dt 2 { ^ `__gk_ldl32` } {} ^ `__gk_ldd32` } {}
    ? == dt 1 { ^ `__gk_ldf` } {} ? == dt 2 { ^ `__gk_ldl` } {} ^ `__gk_ldd`
}

@ __gkc_dst i dt b narrow → s {
    ? narrow { ? == dt 1 { ^ `__gk_stf32` } {} ? == dt 2 { ^ `__gk_stl32` } {} ^ `__gk_std32` } {}
    ? == dt 1 { ^ `__gk_stf` } {} ? == dt 2 { ^ `__gk_stl` } {} ^ `__gk_std`
}

// The device buffer binding `k` is bound to.
@ __gkc_dbuf GkCall c i k → GkBuf { ^ ( vec_at [GkBuf] . c db ( vec_at [i] . c slots k ) ) }

// The 16-bit float buffer binding `k` (kind 12) is bound to.
@ __gkc_hbuf GkCall c i k → GkHBuf { ^ ( vec_at [GkHBuf] . c hb ( vec_at [i] . c slots k ) ) }

// The byte buffer binding `k` (kind 13) is bound to.
@ __gkc_bbuf GkCall c i k → GkBBuf { ^ ( vec_at [GkBBuf] . c qb ( vec_at [i] . c slots k ) ) }

// Is device, half or byte buffer binding `k` there, with an element (a
// byte buffer: a whole word)?
// Binding k lives on the kit's own device: a pointer into another device's
// memory is not an address a kernel on this one can use (the driver gives a
// kernel no access to a device it has no peer mapping with), so it is
// refused like a dead buffer, before anything is built or launched. (A
// census kit's buffers are host memory: it launches nothing.)
@ __gkc_ondev GpuKit kit GkCall c i k → b {
    ? ( _gk_census kit ) { ^ T } {}
    : i want . ( gk_gpu kit ) ctx
    : i kd ( vec_at [i] . c kinds k )
    ? | | == kd 13 == kd 14 == kd 15 { ^ == ( _gk_mem_ctx . ( __gkc_bbuf c k ) mem kit ) want } {}
    ? == kd 12 { ^ == ( _gk_mem_ctx . ( __gkc_hbuf c k ) mem kit ) want } {}
    ^ == ( _gk_mem_ctx . ( __gkc_dbuf c k ) mem kit ) want
}

@ __gkc_live GkCall c i k → b {
    ? | | == ( vec_at [i] . c kinds k ) 13 == ( vec_at [i] . c kinds k ) 14 == ( vec_at [i] . c kinds k ) 15 {
        : GkBBuf q ( __gkc_bbuf c k )
        ^ & ( gk_bbuf_ok q ) >= . q n 4
    } {}
    ? == ( vec_at [i] . c kinds k ) 12 {
        : GkHBuf h ( __gkc_hbuf c k )
        ^ & ( gk_hbuf_ok h ) > . h n 0
    } {}
    : GkBuf bk ( __gkc_dbuf c k )
    ^ & ( gk_buf_ok bk ) > . bk n 0
}

// Can LD4 read device buffer binding `k` — f32, 16-byte aligned, at
// least one group of 4? (Part of the cache key: a launch over a buffer
// that cannot builds anew, and its LD4 is refused.)
@ __gkc_aligned4 GkCall c i k → b {
    : GkBuf bk ( __gkc_dbuf c k )
    ^ & & == . bk dtype GK_F32 == 0 % . bk dptr 16 >= . bk n 4
}

// Can LDQ read byte-buffer binding `k` — 16-byte aligned, at least one
// whole group of 16? (Part of the cache key, as __gkc_aligned4.)
@ __gkc_alignedq GkCall c i k → b {
    : i kd ( vec_at [i] . c kinds k )
    ? | == kd 13 == kd 14 {} { ^ F }
    : GkBBuf q ( __gkc_bbuf c k )
    ^ & == 0 % . q dptr 16 >= . q n 16
}

// The names LD4 and the MMAs assign (their last four arguments): per
// thread, whatever the uniformity walk would make of them.
// A token that is a plain name (a letter or `_`, then letters, digits, `_`).
@ __gkc_name_tok s w → b {
    : ( Slice u ) b ( slice_of_str w )
    : i n ( slice_len [u] b )
    ? == n 0 { ^ F } {}
    ? ( __gkc_alpha ( slice_byte b 0 ) ) {} { ^ F }
    : ~ i k 1
    ~ < k n { ? | ( __gkc_alpha ( slice_byte b k ) ) ( __gkc_digit ( slice_byte b k ) ) {} { ^ F } = k + k 1 }
    ^ T
}

@ __gkc_ld4_targets ( Vec String ) t → String {
    : ~ String o ( string_new )
    : i n ( vec_len [String] t )
    : ~ i k 0
    ~ < k n {
        ? & | ( __gkc_word_in `LD4 LDQ` ( __gkc_ti t k ) ) ( __gkc_word_in `MMA16816 IMMA16832 IMMA16816` ( __gkc_ti t k ) ) ( __gkc_eq ( __gkc_ti t + k 1 ) `(` ) {
            : i cl ( __gkc_close t + k 1 )
            : ~ i j 1
            ~ < j 8 {
                ? >= - cl j + k 2 { ( string_push_char o 32 ) ( string_push_str o ( __gkc_ti t - cl j ) ) } {}
                = j + j 2
            }
        } {}
        = k + k 1
    }
    ^ o
}

// Its element type, as one character of a cache key (a GkBuf dtype as a
// digit; `h` / `b` for f16 / bf16).
@ __gkc_dtch GkCall c i k → i {
    ? == ( vec_at [i] . c kinds k ) 12 { ^ ? . ( __gkc_hbuf c k ) bf 98 104 } {}
    ? == ( vec_at [i] . c kinds k ) 13 { ^ 113 } {}
    ? == ( vec_at [i] . c kinds k ) 14 { ^ 81 } {}
    ? == ( vec_at [i] . c kinds k ) 15 { ^ 112 } {}
    ^ + 48 . ( __gkc_dbuf c k ) dtype
}

// Binding `k`'s device byte range [lo, hi) (a device or half buffer).
@ __gkc_drange GkCall c i k inout i lo inout i hi → v {
    ? | | == ( vec_at [i] . c kinds k ) 13 == ( vec_at [i] . c kinds k ) 14 == ( vec_at [i] . c kinds k ) 15 {
        : GkBBuf q ( __gkc_bbuf c k )
        = lo . q dptr
        = hi + lo . q n
        ^
    } {}
    ? == ( vec_at [i] . c kinds k ) 12 {
        : GkHBuf h ( __gkc_hbuf c k )
        = lo . h dptr
        = hi + lo * . h n 2
    } {
        : GkBuf bk ( __gkc_dbuf c k )
        = lo . bk dptr
        = hi + lo * . bk n ( gk_buf_esz bk )
    }
}

// Each window's check (per buffer it looks into) and its LD / ST: index
// i of window w is element off + i·stride of its buffer when i < LEN(w),
// else the window's first — so in a loop to LEN(w) the check folds away.
@ __gkc_window_src inout String src GkCall c ( Vec String ) wn ( Vec String ) wb ( Vec i ) wd → v {
    : i nb ( vec_len [String] . c names )
    : ~ i k 0
    ~ < k nb {
        : i kw ( vec_at [i] . c kinds k )
        : ~ String p ( string_from `__gk_p` )
        ( string_push_int p k )
        : ~ String ln ( string_from `__gk_n` )
        ( string_push_int ln k )
        // (written: a device buffer bound writable, or a Vec / view output;
        // a half window's load is the element as a float, as LD's is)
        : b wrt | | == kw 9 == kw 14 | | == kw 1 == kw 3 | == kw 10 == kw 11
        : s cv ? == kw 12 ? . ( __gkc_hbuf c k ) bf `__gk_b2f(` `__gk_h2f(` ``
        ( __gkc_win_emit src ( string_data ( vec_at [String] . c names k ) ) ( string_data p ) ( string_data ln ) cv | == kw 13 == kw 14 wrt == kw 14 wn wb wd )
        = k + k 1
    }
}

// The windows into a cooperative body's shared arrays (`shn` names, `shz`
// sizes): the same checks against the array's own size — a number, so a
// window of constant extents is checked when the kernel is compiled.
@ __gkc_shwindow_src inout String src ( Vec String ) shn ( Vec i ) shz ( Vec String ) wn ( Vec String ) wb ( Vec i ) wd → v {
    : ~ i k 0
    ~ < k ( vec_len [String] shn ) {
        : s nm ( string_data ( vec_at [String] shn k ) )
        : ~ String p ( string_from `__gk_sh_` )
        ( string_push_str p nm )
        : ~ String ln ( string_new )
        ( string_push_int ln ( vec_at [i] shz k ) )
        ( string_push_str ln `LL` )
        ( __gkc_win_emit src nm ( string_data p ) ( string_data ln ) `` F T F wn wb wd )
        = k + k 1
    }
}

// The checks, loads and stores of the windows into buffer `nm` — at `p`,
// `ln` elements long. `cv` converts a loaded element (a half buffer's),
// `bytes` loads a byte, `wrt` lets a window store, `st8` stores a byte.
@ __gkc_win_emit inout String src s nm s p s ln s cv b bytes b wrt b st8 ( Vec String ) wn ( Vec String ) wb ( Vec i ) wd → v {
    : ~ b used F
    : ~ b used2 F
    : ~ b used3 F
    : ~ i j 0
    ~ < j ( vec_len [String] wb ) {
        ? ( __gkc_eq ( string_data ( vec_at [String] wb j ) ) nm ) { ? == 2 ( vec_at [i] wd j ) { = used2 T } ? == 3 ( vec_at [i] wd j ) { = used3 T } { = used T } } {}
        = j + j 1
    }
    : s cl ? ( __gkc_eq cv `` ) `` `)`
    ? used {
        // A window that does not fit — an empty one included, whose
        // offset nothing else bounds — becomes the empty window at 0
        // (the buffer has an element 0: a launch refuses empty buffers).
        ( string_push_str src `#undef __GK_WCHK_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_WCHK_` ) ( string_push_str src nm )
        ( string_push_str src `(o, l, s) if ((o) < 0 || (l) <= 0 || (s) < 1 || (o) >= ` ) ( string_push_str src ln )
        ( string_push_str src ` || __GK_PAST((l) - 1, (s), ` ) ( string_push_str src ln )
        ( string_push_str src ` - 1 - (o))) { (o) = 0; (l) = 0; }\n` )
    } {}
    ? used2 {
        // A 2-D window: rows of `nc` elements, `s` apart. The last
        // element, o + (nr - 1)·s + nc - 1, is inside the buffer.
        ( string_push_str src `#undef __GK_WCHK2_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_WCHK2_` ) ( string_push_str src nm )
        ( string_push_str src `(o, nr, s, nc) if ((o) < 0 || (nr) <= 0 || (nc) <= 0 || (s) < 1 || (o) >= ` ) ( string_push_str src ln )
        ( string_push_str src ` || (nc) - 1 > ` ) ( string_push_str src ln ) ( string_push_str src ` - 1 - (o) || __GK_PAST((nr) - 1, (s), ` ) ( string_push_str src ln )
        ( string_push_str src ` - (o) - (nc))) { (o) = 0; (nr) = 0; (nc) = 0; }\n` )
    } {}
    ? used3 {
        // A 3-D window: `np` planes `ps` apart, each `nr` rows of `nc`
        // elements `s` apart. The last element, o + (np - 1)·ps +
        // (nr - 1)·s + nc - 1, is inside the buffer.
        ( string_push_str src `#undef __GK_WCHK3_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_WCHK3_` ) ( string_push_str src nm )
        ( string_push_str src `(o, np, ps, nr, s, nc) if ((o) < 0 || (np) <= 0 || (nr) <= 0 || (nc) <= 0 || (ps) < 1 || (s) < 1 || (o) >= ` ) ( string_push_str src ln )
        ( string_push_str src ` || (nc) - 1 > ` ) ( string_push_str src ln ) ( string_push_str src ` - 1 - (o) || __GK_PAST2((np) - 1, (ps), (nr) - 1, (s), ` ) ( string_push_str src ln )
        ( string_push_str src ` - (o) - (nc))) { (o) = 0; (np) = 0; (nr) = 0; (nc) = 0; }\n` )
    } {}
    = j 0
    ~ < j ( vec_len [String] wb ) {
        ? ( __gkc_eq ( string_data ( vec_at [String] wb j ) ) nm ) {
            : s w ( string_data ( vec_at [String] wn j ) )
            ? == 3 ( vec_at [i] wd j ) {
                ( string_push_str src `#undef __GK_LD3_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_LD3_` ) ( string_push_str src w )
                ( string_push_str src ? bytes `(q, r, c) ((unsigned int)` `(q, r, c) (` ) ( string_push_str src cv ) ( string_push_str src p ) ( string_push_str src `[__gk_wo_` ) ( string_push_str src w )
                ( string_push_str src ` + __GK_WI((q), __gk_wp_` ) ( string_push_str src w ) ( string_push_str src `) * __gk_wq_` ) ( string_push_str src w )
                ( string_push_str src ` + __GK_WI((r), __gk_wr_` ) ( string_push_str src w ) ( string_push_str src `) * __gk_ws_` ) ( string_push_str src w )
                ( string_push_str src ` + __GK_WI((c), __gk_wc_` ) ( string_push_str src w ) ( string_push_str src `)])` ) ( string_push_str src cl ) ( string_push_str src `\n` )
                ? wrt {
                    ( string_push_str src `#undef __GK_ST3_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_ST3_` ) ( string_push_str src w )
                    ( string_push_str src `(q, r, c, v) __GK_WST3(` ) ( string_push_str src p )
                    ( string_push_str src `, __gk_wo_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wp_` ) ( string_push_str src w )
                    ( string_push_str src `, __gk_wq_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wr_` ) ( string_push_str src w )
                    ( string_push_str src `, __gk_ws_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wc_` ) ( string_push_str src w )
                    ( string_push_str src ? st8 `, (q), (r), (c), (unsigned int)(v))\n` `, (q), (r), (c), (v))\n` )
                } {}
            } ? == 2 ( vec_at [i] wd j ) {
                ( string_push_str src `#undef __GK_LD2_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_LD2_` ) ( string_push_str src w )
                ( string_push_str src ? bytes `(r, c) ((unsigned int)` `(r, c) (` ) ( string_push_str src cv ) ( string_push_str src p ) ( string_push_str src `[__gk_wo_` ) ( string_push_str src w )
                ( string_push_str src ` + __GK_WI((r), __gk_wr_` ) ( string_push_str src w ) ( string_push_str src `) * __gk_ws_` ) ( string_push_str src w )
                ( string_push_str src ` + __GK_WI((c), __gk_wc_` ) ( string_push_str src w ) ( string_push_str src `)])` ) ( string_push_str src cl ) ( string_push_str src `\n` )
                ? wrt {
                    ( string_push_str src `#undef __GK_ST2_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_ST2_` ) ( string_push_str src w )
                    ( string_push_str src `(r, c, v) __GK_WST2(` ) ( string_push_str src p )
                    ( string_push_str src `, __gk_wo_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wr_` ) ( string_push_str src w )
                    ( string_push_str src `, __gk_ws_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wc_` ) ( string_push_str src w )
                    ( string_push_str src ? st8 `, (r), (c), (unsigned int)(v))\n` `, (r), (c), (v))\n` )
                } {}
            } {
                ? bytes {
                    // LD16 / LD32 of a byte window (__gk_wword): the aligned
                    // 2- / 4-byte word holding byte i while that word lies
                    // inside the window, else the window's first whole word;
                    // a window holding no whole word (or strided) reads its
                    // buffer's word, clamped as a buffer load is
                    ( string_push_str src `#undef __GK_LD16_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_LD16_` ) ( string_push_str src w )
                    ( string_push_str src `(i) __gk_wword(` ) ( string_push_str src p ) ( string_push_str src `, ` ) ( string_push_str src ln )
                    ( string_push_str src `, __gk_wo_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wl_` ) ( string_push_str src w ) ( string_push_str src `, __gk_ws_` ) ( string_push_str src w ) ( string_push_str src `, (long long)(i), 2)\n` )
                    ( string_push_str src `#undef __GK_LD32_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_LD32_` ) ( string_push_str src w )
                    ( string_push_str src `(i) __gk_wword(` ) ( string_push_str src p ) ( string_push_str src `, ` ) ( string_push_str src ln )
                    ( string_push_str src `, __gk_wo_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wl_` ) ( string_push_str src w ) ( string_push_str src `, __gk_ws_` ) ( string_push_str src w ) ( string_push_str src `, (long long)(i), 4)\n` )
                } {}
                // (a byte window's load is the byte, as a byte buffer's LD is)
                ( string_push_str src `#undef __GK_LD_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_LD_` ) ( string_push_str src w )
                ( string_push_str src ? bytes `(i) ((unsigned int)` `(i) (` ) ( string_push_str src cv ) ( string_push_str src p ) ( string_push_str src `[__gk_wo_` ) ( string_push_str src w )
                ( string_push_str src ` + __GK_WI((i), __gk_wl_` ) ( string_push_str src w )
                ( string_push_str src `) * __gk_ws_` ) ( string_push_str src w ) ( string_push_str src `])` ) ( string_push_str src cl ) ( string_push_str src `\n` )
                ? wrt {
                    ( string_push_str src `#undef __GK_ST_` ) ( string_push_str src w ) ( string_push_str src `\n#define __GK_ST_` ) ( string_push_str src w )
                    ( string_push_str src `(i, v) __GK_WST(` ) ( string_push_str src p )
                    ( string_push_str src `, __gk_wo_` ) ( string_push_str src w ) ( string_push_str src `, __gk_wl_` ) ( string_push_str src w )
                    ( string_push_str src `, __gk_ws_` ) ( string_push_str src w ) ( string_push_str src ? st8 `, (i), (unsigned int)(v))\n` `, (i), (v))\n` )
                } {}
            }
        } {}
        = j + j 1
    }
}

// The source of a block launch: the checked accessors of every device
// buffer and shared array, then the kernel around `body`.
// A buffer's length parameter: its own name, or (gk_call_exact) a spare
// one while the kernel's prologue holds the length as a constant.
@ __gkc_nparam inout String src i k b exact → v {
    ( string_push_str src `, long long __gk_n` ) ( string_push_int src k )
    ? exact { ( string_push_char src 95 ) } {}
}

@ __gkc_source_dev GkCall c s ent s body ( Vec String ) shn ( Vec i ) sht ( Vec i ) shz b coop b narrow ( Vec String ) lcn ( Vec i ) lct ( Vec i ) lcz i block ( Vec String ) wn ( Vec String ) wb ( Vec i ) wd → String {
    : b wants4 >= ( nurl_str_find body `LDV4` ) 0
    : ~ String src ( string_from ( __gkc_header ) )
    ? ( __gkc_wants_vec body ) { ( string_push_str src ( __gkc_vec_header ) ) } {}
    ? coop {
        ( string_push_str src `#ifndef __GK_COOP_H
#define __GK_COOP_H
#define SYNC() __syncthreads()
#define SHARED_D(nm, N) __GK_SH_##nm
#define SHARED_F(nm, N) __GK_SH_##nm
#define SHARED_L(nm, N) __GK_SH_##nm
#define SHFL_DOWN(v, o) __gk_shfl_down((v), (int)(o))
#define SHFL_XOR(v, m) __gk_shfl_xor((v), (int)(m))
#define MMA16816(a0, a1, a2, a3, b0, b1, c0, c1, c2, c3) __gk_mma16816((unsigned)(a0), (unsigned)(a1), (unsigned)(a2), (unsigned)(a3), (unsigned)(b0), (unsigned)(b1), &(c0), &(c1), &(c2), &(c3))
#define IMMA16832(a0, a1, a2, a3, b0, b1, c0, c1, c2, c3) __gk_imma16832((unsigned)(a0), (unsigned)(a1), (unsigned)(a2), (unsigned)(a3), (unsigned)(b0), (unsigned)(b1), &(c0), &(c1), &(c2), &(c3))
#define IMMA16816(a0, a1, b0, c0, c1, c2, c3) __gk_imma16816((unsigned)(a0), (unsigned)(a1), (unsigned)(b0), &(c0), &(c1), &(c2), &(c3))
#ifdef __CUDACC__
static __device__ inline void __gk_mma16816(unsigned a0, unsigned a1, unsigned a2, unsigned a3, unsigned b0, unsigned b1, float* c0, float* c1, float* c2, float* c3) {
#if __CUDA_ARCH__ >= 800
    asm volatile("mma.sync.aligned.m16n8k16.row.col.f32.f16.f16.f32 {%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};" : "+f"(*c0), "+f"(*c1), "+f"(*c2), "+f"(*c3) : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
    // (before sm_80 the m16n8k16 f16 form does not exist: the same product
    // from the fragments by shuffles — lane 4·r + j holds A row r's k pair
    // j (a0/a1 rows g / g + 8, a2/a3 the k + 8 half) and B column r's k pair
    // j (b0, b1 the k + 8 half); slow, and the same sums)
    int lane = (int)(threadIdx.x & 31u);
    int g = lane >> 2, t4 = lane & 3;
    float s0 = *c0, s1 = *c1, s2 = *c2, s3 = *c3;
    for (int hi = 0; hi < 2; hi++) {
        for (int kk = 0; kk < 4; kk++) {
            unsigned r0 = __shfl_sync(0xffffffffu, hi ? a2 : a0, g * 4 + kk);
            unsigned r1 = __shfl_sync(0xffffffffu, hi ? a3 : a1, g * 4 + kk);
            unsigned q0 = __shfl_sync(0xffffffffu, hi ? b1 : b0, (2 * t4) * 4 + kk);
            unsigned q1 = __shfl_sync(0xffffffffu, hi ? b1 : b0, (2 * t4 + 1) * 4 + kk);
            for (int e = 0; e < 2; e++) {
                float x0 = __gk_h2f((unsigned short)(e ? r0 >> 16 : r0 & 65535u));
                float x1 = __gk_h2f((unsigned short)(e ? r1 >> 16 : r1 & 65535u));
                float y0 = __gk_h2f((unsigned short)(e ? q0 >> 16 : q0 & 65535u));
                float y1 = __gk_h2f((unsigned short)(e ? q1 >> 16 : q1 & 65535u));
                s0 += x0 * y0; s1 += x0 * y1; s2 += x1 * y0; s3 += x1 * y1;
            }
        }
    }
    *c0 = s0; *c1 = s1; *c2 = s2; *c3 = s3;
#endif
}
// The int8 MMAs (row.col, s8 in, s32 accumulate): m16n8k32 — a0/a1 rows g /
// g + 8 at k 4·t4.., a2/a3 the same rows at k 16 + 4·t4.., b0/b1 column g
// at k 4·t4.. / 16 + 4·t4.. — and m16n8k16 (a0/a1, b0: the first half).
// Every product and sum is an integer: exact, in any order. Before sm_80
// the same sums from the fragments gathered by shuffles.
static __device__ inline void __gk_imma16832(unsigned a0, unsigned a1, unsigned a2, unsigned a3, unsigned b0, unsigned b1, int* c0, int* c1, int* c2, int* c3) {
#if __CUDA_ARCH__ >= 800
    asm volatile("mma.sync.aligned.m16n8k32.row.col.s32.s8.s8.s32 {%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};" : "+r"(*c0), "+r"(*c1), "+r"(*c2), "+r"(*c3) : "r"(a0), "r"(a1), "r"(a2), "r"(a3), "r"(b0), "r"(b1));
#else
    int lane = (int)(threadIdx.x & 31u);
    int g = lane >> 2, t4 = lane & 3;
    int s0 = *c0, s1 = *c1, s2 = *c2, s3 = *c3;
    for (int j = 0; j < 4; j++) {
        unsigned r0 = __shfl_sync(0xffffffffu, a0, g * 4 + j), r1 = __shfl_sync(0xffffffffu, a1, g * 4 + j);
        unsigned r2 = __shfl_sync(0xffffffffu, a2, g * 4 + j), r3 = __shfl_sync(0xffffffffu, a3, g * 4 + j);
        unsigned p0 = __shfl_sync(0xffffffffu, b0, (2 * t4) * 4 + j), p1 = __shfl_sync(0xffffffffu, b1, (2 * t4) * 4 + j);
        unsigned q0 = __shfl_sync(0xffffffffu, b0, (2 * t4 + 1) * 4 + j), q1 = __shfl_sync(0xffffffffu, b1, (2 * t4 + 1) * 4 + j);
        s0 = __gk_dp4a((int)r2, (int)p1, __gk_dp4a((int)r0, (int)p0, s0));
        s1 = __gk_dp4a((int)r2, (int)q1, __gk_dp4a((int)r0, (int)q0, s1));
        s2 = __gk_dp4a((int)r3, (int)p1, __gk_dp4a((int)r1, (int)p0, s2));
        s3 = __gk_dp4a((int)r3, (int)q1, __gk_dp4a((int)r1, (int)q0, s3));
    }
    *c0 = s0; *c1 = s1; *c2 = s2; *c3 = s3;
#endif
}
static __device__ inline void __gk_imma16816(unsigned a0, unsigned a1, unsigned b0, int* c0, int* c1, int* c2, int* c3) {
#if __CUDA_ARCH__ >= 800
    asm volatile("mma.sync.aligned.m16n8k16.row.col.s32.s8.s8.s32 {%0,%1,%2,%3}, {%4,%5}, {%6}, {%0,%1,%2,%3};" : "+r"(*c0), "+r"(*c1), "+r"(*c2), "+r"(*c3) : "r"(a0), "r"(a1), "r"(b0));
#else
    int lane = (int)(threadIdx.x & 31u);
    int g = lane >> 2, t4 = lane & 3;
    int s0 = *c0, s1 = *c1, s2 = *c2, s3 = *c3;
    for (int j = 0; j < 4; j++) {
        unsigned r0 = __shfl_sync(0xffffffffu, a0, g * 4 + j), r1 = __shfl_sync(0xffffffffu, a1, g * 4 + j);
        unsigned p0 = __shfl_sync(0xffffffffu, b0, (2 * t4) * 4 + j), q0 = __shfl_sync(0xffffffffu, b0, (2 * t4 + 1) * 4 + j);
        s0 = __gk_dp4a((int)r0, (int)p0, s0); s1 = __gk_dp4a((int)r0, (int)q0, s1);
        s2 = __gk_dp4a((int)r1, (int)p0, s2); s3 = __gk_dp4a((int)r1, (int)q0, s3);
    }
    *c0 = s0; *c1 = s1; *c2 = s2; *c3 = s3;
#endif
}
static __device__ inline float __gk_shfl_down(float v, int o) { return __shfl_down_sync(0xffffffffu, v, (unsigned)o > 31u ? 0u : (unsigned)o); }
static __device__ inline float __gk_shfl_xor(float v, int m) { return __shfl_xor_sync(0xffffffffu, v, (unsigned)m > 31u ? 0 : m); }
static __device__ inline double __gk_shfl_down(double v, int o) { return __shfl_down_sync(0xffffffffu, v, (unsigned)o > 31u ? 0u : (unsigned)o); }
static __device__ inline double __gk_shfl_xor(double v, int m) { return __shfl_xor_sync(0xffffffffu, v, (unsigned)m > 31u ? 0 : m); }
static __device__ inline long long __gk_shfl_down(long long v, int o) { return __shfl_down_sync(0xffffffffu, v, (unsigned)o > 31u ? 0u : (unsigned)o); }
static __device__ inline long long __gk_shfl_xor(long long v, int m) { return __shfl_xor_sync(0xffffffffu, v, (unsigned)m > 31u ? 0 : m); }
static __device__ inline int __gk_shfl_down(int v, int o) { return __shfl_down_sync(0xffffffffu, v, (unsigned)o > 31u ? 0u : (unsigned)o); }
static __device__ inline int __gk_shfl_xor(int v, int m) { return __shfl_xor_sync(0xffffffffu, v, (unsigned)m > 31u ? 0 : m); }
#else
static inline float __gk_shfl_down(float v, int o) { __shared__ float __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); unsigned l = (unsigned)o > 31u ? 32u : (unsigned)(t & 31) + (unsigned)o; float r = l < 32u ? __gk_x[(t & ~31) + (int)l] : v; __syncthreads(); return r; }
static inline float __gk_shfl_xor(float v, int m) { __shared__ float __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); float r = (unsigned)m > 31u ? v : __gk_x[(t & ~31) + ((t & 31) ^ m)]; __syncthreads(); return r; }
static inline double __gk_shfl_down(double v, int o) { __shared__ double __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); unsigned l = (unsigned)o > 31u ? 32u : (unsigned)(t & 31) + (unsigned)o; double r = l < 32u ? __gk_x[(t & ~31) + (int)l] : v; __syncthreads(); return r; }
static inline double __gk_shfl_xor(double v, int m) { __shared__ double __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); double r = (unsigned)m > 31u ? v : __gk_x[(t & ~31) + ((t & 31) ^ m)]; __syncthreads(); return r; }
static inline long long __gk_shfl_down(long long v, int o) { __shared__ long long __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); unsigned l = (unsigned)o > 31u ? 32u : (unsigned)(t & 31) + (unsigned)o; long long r = l < 32u ? __gk_x[(t & ~31) + (int)l] : v; __syncthreads(); return r; }
static inline long long __gk_shfl_xor(long long v, int m) { __shared__ long long __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); long long r = (unsigned)m > 31u ? v : __gk_x[(t & ~31) + ((t & 31) ^ m)]; __syncthreads(); return r; }
static inline int __gk_shfl_down(int v, int o) { __shared__ int __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); unsigned l = (unsigned)o > 31u ? 32u : (unsigned)(t & 31) + (unsigned)o; int r = l < 32u ? __gk_x[(t & ~31) + (int)l] : v; __syncthreads(); return r; }
static inline int __gk_shfl_xor(int v, int m) { __shared__ int __gk_x[1024]; int t = threadIdx.x; __gk_x[t] = v; __syncthreads(); int r = (unsigned)m > 31u ? v : __gk_x[(t & ~31) + ((t & 31) ^ m)]; __syncthreads(); return r; }
static inline float __gk_hh(unsigned w, int hi) { return __gk_h2f(hi ? (w >> 16) : (w & 65535u)); }
// One warp's m16n8k16 (row.col, f16 in, f32 accumulate): every lane posts its
// fragments, then each forms its four outputs from the whole tiles.
static inline void __gk_mma16816(unsigned a0, unsigned a1, unsigned a2, unsigned a3, unsigned b0, unsigned b1, float* c0, float* c1, float* c2, float* c3) {
    __shared__ unsigned __gk_ma[1024 * 4]; __shared__ unsigned __gk_mb[1024 * 2];
    int t = threadIdx.x, w = t & ~31, lane = t & 31, g = lane >> 2, t4 = lane & 3;
    __gk_ma[4 * t] = a0; __gk_ma[4 * t + 1] = a1; __gk_ma[4 * t + 2] = a2; __gk_ma[4 * t + 3] = a3;
    __gk_mb[2 * t] = b0; __gk_mb[2 * t + 1] = b1;
    __syncthreads();
    float* outs[4] = { c0, c1, c2, c3 };
    for (int q = 0; q < 4; q++) {
        int r = g + ((q >> 1) << 3), n = 2 * t4 + (q & 1);
        float acc = *outs[q];
        for (int k = 0; k < 16; k++) {
            int la = w + (r & 7) * 4 + ((k & 7) >> 1), ra = (r >= 8 ? 1 : 0) + (k >= 8 ? 2 : 0);
            int lb = w + n * 4 + ((k & 7) >> 1), rb = k >= 8 ? 1 : 0;
            acc += __gk_hh(__gk_ma[4 * la + ra], k & 1) * __gk_hh(__gk_mb[2 * lb + rb], k & 1);
        }
        *outs[q] = acc;
    }
    __syncthreads();
}
// The int8 MMAs: every lane posts its fragments, then each forms its four
// outputs from the whole tiles — summed as unsigned words, so an overflow
// wraps as the device's int32 MMA does instead of being undefined (A row r, k: lane 4·(r & 7) + (k & 15) / 4,
// register (r >= 8) + 2·(k >= 16); B column n: lane 4·n + (k & 15) / 4,
// register k >= 16; byte k & 3).
static inline void __gk_imma16832(unsigned a0, unsigned a1, unsigned a2, unsigned a3, unsigned b0, unsigned b1, int* c0, int* c1, int* c2, int* c3) {
    __shared__ unsigned __gk_ia[1024 * 4]; __shared__ unsigned __gk_ib[1024 * 2];
    int t = threadIdx.x, w = t & ~31, lane = t & 31, g = lane >> 2, t4 = lane & 3;
    __gk_ia[4 * t] = a0; __gk_ia[4 * t + 1] = a1; __gk_ia[4 * t + 2] = a2; __gk_ia[4 * t + 3] = a3;
    __gk_ib[2 * t] = b0; __gk_ib[2 * t + 1] = b1;
    __syncthreads();
    int* outs[4] = { c0, c1, c2, c3 };
    for (int q = 0; q < 4; q++) {
        int r = g + ((q >> 1) << 3), n = 2 * t4 + (q & 1);
        unsigned acc = (unsigned)*outs[q];
        for (int k = 0; k < 32; k++) {
            unsigned wa = __gk_ia[4 * (w + (r & 7) * 4 + ((k & 15) >> 2)) + (r >= 8 ? 1 : 0) + (k >= 16 ? 2 : 0)];
            unsigned wb = __gk_ib[2 * (w + n * 4 + ((k & 15) >> 2)) + (k >= 16 ? 1 : 0)];
            acc += (unsigned)((int)(signed char)(wa >> (8 * (k & 3))) * (int)(signed char)(wb >> (8 * (k & 3))));
        }
        *outs[q] = (int)acc;
    }
    __syncthreads();
}
static inline void __gk_imma16816(unsigned a0, unsigned a1, unsigned b0, int* c0, int* c1, int* c2, int* c3) {
    __shared__ unsigned __gk_ja[1024 * 2]; __shared__ unsigned __gk_jb[1024];
    int t = threadIdx.x, w = t & ~31, lane = t & 31, g = lane >> 2, t4 = lane & 3;
    __gk_ja[2 * t] = a0; __gk_ja[2 * t + 1] = a1; __gk_jb[t] = b0;
    __syncthreads();
    int* outs[4] = { c0, c1, c2, c3 };
    for (int q = 0; q < 4; q++) {
        int r = g + ((q >> 1) << 3), n = 2 * t4 + (q & 1);
        unsigned acc = (unsigned)*outs[q];
        for (int k = 0; k < 16; k++) {
            unsigned wa = __gk_ja[2 * (w + (r & 7) * 4 + (k >> 2)) + (r >= 8 ? 1 : 0)];
            unsigned wb = __gk_jb[w + n * 4 + (k >> 2)];
            acc += (unsigned)((int)(signed char)(wa >> (8 * (k & 3))) * (int)(signed char)(wb >> (8 * (k & 3))));
        }
        *outs[q] = (int)acc;
    }
    __syncthreads();
}
#endif
#endif
` )
    } {}
    : i nb ( vec_len [String] . c names )
    : ~ i k 0
    ~ < k nb {
        : i kd ( vec_at [i] . c kinds k )
        ? | == kd 8 == kd 9 {
            : s nm ( string_data ( vec_at [String] . c names k ) )
            : i dt . ( __gkc_dbuf c k ) dtype
            ( string_push_str src `#undef __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `(i) ` )
            ( string_push_str src ( __gkc_dld dt narrow ) ) ( string_push_str src `(__gk_p` ) ( string_push_int src k )
            ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i))\n` )
            ? ( __gkc_aligned4 c k ) {
                ( string_push_str src `#undef __GK_LD4_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LD4_` ) ( string_push_str src nm )
                ( string_push_str src ? narrow `(i, a0, a1, a2, a3) __GK_LD4N(__gk_p` `(i, a0, a1, a2, a3) __GK_LD4W(__gk_p` ) ( string_push_int src k )
                ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i), a0, a1, a2, a3)\n` )
                ? wants4 {
                    ( string_push_str src `#undef __GK_LDV4_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LDV4_` ) ( string_push_str src nm )
                    ( string_push_str src `(i) __gk_ldv4(__gk_p` ) ( string_push_int src k )
                    ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i))\n` )
                } {}
            } {}
            ? == kd 9 {
                ( string_push_str src `#undef __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `(i, v) ` )
                ( string_push_str src ( __gkc_dst dt narrow ) ) ( string_push_str src `(__gk_p` ) ( string_push_int src k )
                ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i), (v))\n` )
            } {}
        } {}
        ? == kd 12 {
            : s nm ( string_data ( vec_at [String] . c names k ) )
            ( string_push_str src `#undef __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `(i) ` )
            ( string_push_str src ? . ( __gkc_hbuf c k ) bf `__gk_ldb` `__gk_ldh` ) ( string_push_str src ? narrow `32(__gk_p` `(__gk_p` ) ( string_push_int src k )
            ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i))\n` )
        } {}
        ? | == kd 13 == kd 14 {
            : s nm ( string_data ( vec_at [String] . c names k ) )
            ? == kd 14 {
                ( string_push_str src `#undef __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_ST_` ) ( string_push_str src nm )
                ( string_push_str src ? narrow `(i, v) __gk_stu8_32(__gk_p` `(i, v) __gk_stu8(__gk_p` ) ( string_push_int src k )
                ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i), (v))\n` )
            } {}
            ? ( __gkc_alignedq c k ) {
                ( string_push_str src `#undef __GK_LDQ_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LDQ_` ) ( string_push_str src nm )
                ( string_push_str src ? narrow `(i, a0, a1, a2, a3) __GK_LDQN(__gk_p` `(i, a0, a1, a2, a3) __GK_LDQW(__gk_p` ) ( string_push_int src k )
                ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i), a0, a1, a2, a3)\n` )
            } {}
            : ~ i w8 0
            ~ < w8 3 {
                : s pre ? == w8 0 `LD_` ? == w8 1 `LD16_` `LD32_`
                : s fn ? == w8 0 `__gk_ldu8` ? == w8 1 `__gk_ldu16` `__gk_ldu32`
                ( string_push_str src `#undef __GK_` ) ( string_push_str src pre ) ( string_push_str src nm )
                ( string_push_str src `\n#define __GK_` ) ( string_push_str src pre ) ( string_push_str src nm ) ( string_push_str src `(i) ` )
                ( string_push_str src fn ) ( string_push_str src ? narrow `_32(__gk_p` `(__gk_p` ) ( string_push_int src k )
                ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i))\n` )
                = w8 + w8 1
            }
        } {}
        ? == kd 15 {
            : s nm ( string_data ( vec_at [String] . c names k ) )
            : ~ i w8 0
            ~ < w8 3 {
                : s pre ? == w8 0 `LD_` ? == w8 1 `LD16_` `LD32_`
                : s fn ? == w8 0 `(i) __gk_ldp8(__gk_p` ? == w8 1 `(i) __gk_ldp16(__gk_p` `(i) __gk_ldp32(__gk_p`
                ( string_push_str src `#undef __GK_` ) ( string_push_str src pre ) ( string_push_str src nm )
                ( string_push_str src `\n#define __GK_` ) ( string_push_str src pre ) ( string_push_str src nm )
                ( string_push_str src fn ) ( string_push_int src k )
                ( string_push_str src `, __gk_n` ) ( string_push_int src k ) ( string_push_str src `, (long long)(i))\n` )
                = w8 + w8 1
            }
        } {}
        = k + k 1
    }
    ( __gkc_local_src src lcn lct lcz )
    ( __gkc_window_src src c wn wb wd )
    : i ns ( vec_len [String] shn )
    = k 0
    ~ < k ns {
        : s nm ( string_data ( vec_at [String] shn k ) )
        : i ty ( vec_at [i] sht k )
        : i z ( vec_at [i] shz k )
        : i dt ? == ty 0 0 ? == ty 1 1 2
        // (a float array of whole groups of four is 16-byte aligned, and
        // LD4 reads it a group at a time: one 16-byte shared load)
        : b sh4 & == ty 1 & >= z 4 == % z 4 0
        ( string_push_str src `#undef __GK_SH_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_SH_` ) ( string_push_str src nm ) ( string_push_str src ? sh4 ` alignas(16) __shared__ ` ` __shared__ ` )
        ( string_push_str src ( __gkc_dty dt ) ) ( string_push_str src ` __gk_sh_` ) ( string_push_str src nm )
        ( string_push_char src 91 ) ( string_push_int src z ) ( string_push_char src 93 )
        ( string_push_str src `; for (long long __gk_z = tid; __gk_z < ` ) ( string_push_int src z )
        ( string_push_str src `; __gk_z += bdim) __gk_sh_` ) ( string_push_str src nm ) ( string_push_str src `[__gk_z] = 0; __syncthreads()\n` )
        ( string_push_str src `#undef __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LD_` ) ( string_push_str src nm ) ( string_push_str src `(i) ` ) ( string_push_str src ( __gkc_dld dt narrow ) )
        ( string_push_str src `(__gk_sh_` ) ( string_push_str src nm ) ( string_push_str src `, ` ) ( string_push_int src z ) ( string_push_str src `, (long long)(i))\n` )
        ( string_push_str src `#undef __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_ST_` ) ( string_push_str src nm ) ( string_push_str src `(i, v) ` ) ( string_push_str src ( __gkc_dst dt narrow ) )
        ( string_push_str src `(__gk_sh_` ) ( string_push_str src nm ) ( string_push_str src `, ` ) ( string_push_int src z ) ( string_push_str src `, (long long)(i), (v))\n` )
        ? sh4 {
            ( string_push_str src `#undef __GK_LD4_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LD4_` ) ( string_push_str src nm )
            ( string_push_str src `(i, a0, a1, a2, a3) __GK_LD4N(__gk_sh_` ) ( string_push_str src nm ) ( string_push_str src `, ` ) ( string_push_int src z ) ( string_push_str src `, (long long)(i), a0, a1, a2, a3)\n` )
            ? wants4 {
                ( string_push_str src `#undef __GK_LDV4_` ) ( string_push_str src nm ) ( string_push_str src `\n#define __GK_LDV4_` ) ( string_push_str src nm )
                ( string_push_str src `(i) __gk_ldv4(__gk_sh_` ) ( string_push_str src nm ) ( string_push_str src `, ` ) ( string_push_int src z ) ( string_push_str src `, (long long)(i))\n` )
            } {}
        } {}
        = k + k 1
    }
    ( __gkc_shwindow_src src shn shz wn wb wd )
    ( string_push_str src `extern "C" __global__ void ` ) ( string_push_str src ent ) ( string_push_char src 40 )
    = k 0
    ~ < k nb {
        : i kd ( vec_at [i] . c kinds k )
        ? | == kd 8 == kd 9 {
            // (A buffer the kernel only reads overlaps none it writes —
            // __gkc_dev_check refuses that — so it is `__restrict__`: the
            // compiler may read it through the read-only cache and move its
            // loads past the stores.)
            ? == kd 8 { ( string_push_str src `const ` ) } {}
            ( string_push_str src ( __gkc_dty . ( __gkc_dbuf c k ) dtype ) ) ( string_push_str src ? == kd 8 `* __restrict__ __gk_p` `* __gk_p` ) ( string_push_int src k )
            ( __gkc_nparam src k . c exact )
        } ? == kd 12 {
            ( string_push_str src `const unsigned short* __restrict__ __gk_p` ) ( string_push_int src k )
            ( __gkc_nparam src k . c exact )
        } ? | == kd 13 == kd 15 {
            ( string_push_str src `const unsigned char* __restrict__ __gk_p` ) ( string_push_int src k )
            ( __gkc_nparam src k . c exact )
        } ? == kd 14 {
            ( string_push_str src `unsigned char* __gk_p` ) ( string_push_int src k )
            ( __gkc_nparam src k . c exact )
        } {
            ( string_push_str src ? == kd 4 `long long ` `double ` ) ( string_push_str src ( string_data ( vec_at [String] . c names k ) ) )
        }
        ( string_push_str src `, ` )
        = k + k 1
    }
    // (The kernel is built for its block size: `bdim` is that number, and
    // the compiler is told a thread's index is below it — so an index into
    // a shared or per-thread array made of `tid` and loop counters can be
    // seen to be in range, and its check folds away.)
    ( string_push_str src `long long __gk_end) {
long long tid = threadIdx.x; long long bid = blockIdx.x; long long bdim = ` )
    ( string_push_int src block )
    ( string_push_str src `; long long nblocks = gridDim.x;
__GK_ASSUME(threadIdx.x < ` )
    ( string_push_int src block )
    ( string_push_str src `u);
long long gid = bid * bdim + tid; long long nthreads = nblocks * bdim;
(void)tid; (void)bid; (void)bdim; (void)nblocks; (void)gid; (void)nthreads; (void)__gk_end;
` )
    // (gk_call_exact: the lengths the kernel is built for — the key holds
    // them, so these are the buffers' own)
    ? . c exact {
        = k 0
        ~ < k nb {
            : i kd ( vec_at [i] . c kinds k )
            : ~ i ln -1
            ? | == kd 8 == kd 9 { = ln . ( __gkc_dbuf c k ) n } {}
            ? == kd 12 { = ln . ( __gkc_hbuf c k ) n } {}
            ? | | == kd 13 == kd 14 == kd 15 { = ln . ( __gkc_bbuf c k ) n } {}
            ? >= ln 0 {
                ( string_push_str src `const long long __gk_n` ) ( string_push_int src k ) ( string_push_str src ` = ` ) ( string_push_int src ln )
                ( string_push_str src `LL; (void)__gk_n` ) ( string_push_int src k ) ( string_push_str src `_;
` )
            } {}
            = k + k 1
        }
    } {}
    ( string_push_str src `{
` )
    ( string_push_str src body )
    ( string_push_str src `
}
}
` )
    ^ src
}

// Which of the reads that depend on a buffer's alignment `body` makes: 1
// for LD4, 2 for LDQ.
@ __gkc_wide_reads s body → i { ^ + ? | >= ( nurl_str_find body `LD4` ) 0 >= ( nurl_str_find body `LDV4` ) 0 1 0 ? >= ( nurl_str_find body `LDQ` ) 0 2 0 }

// The same for the body a tag stands for, asked of the body once: name and
// tag → what it reads.
@ __gkc_tags0 → ( Locked ( HashMap String i ) ) { ^ ( locked_new [( HashMap String i )] ( map_new [String i] ) ) }

: ( Locked ( HashMap String i ) ) g_gkc_tags ( __gkc_tags0 )

// (`made`: the body, when it had to be made to know, and `asked` is set:
// a body may be empty)
@ __gkc_tag_reads s kname s tag ( @ String ) mk inout String made inout b asked → i {
    : ~ String k ( string_with_cap + + ( nurl_str_len kname ) ( nurl_str_len tag ) 1 )
    ( string_push_str k kname ) ( string_push_char k 5 ) ( string_push_str k tag )
    : i had ( locked_apply [( HashMap String i ) i] g_gkc_tags \ inout ( HashMap String i ) t → i {
        ^ ?? ( map_get_with [String i s] t ( string_data k ) \ s x → i { ^ ( __gkc_hash x ) } \ String a s b → b { ^ ( __gkc_keq a b ) } ) { T v → v F → -1 }
    } )
    ? >= had 0 { ^ had } {}
    = made ( mk )
    = asked T
    : i r ( __gkc_wide_reads ( string_data made ) )
    ( locked_update [( HashMap String i )] g_gkc_tags \ inout ( HashMap String i ) t → v {
        : ?i _o ( map_set [String i] t ( string_clone k ) r \ String x → i { ^ ( __gkc_hash ( string_data x ) ) } \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
    } )
    ^ r
}

// The build behind both: the key holds `ident` — the body itself, or
// (tagged) the caller's tag for it — and `mk` makes the body on a miss.
// SAFETY: as __gkc_host_build, of __gkc_dev_check.
unsafe @ __gkc_dev_build_g GpuKit kit inout GkCall c s kname s ident b tagged ( @ String ) mk i nblocks i block → ( Arc GkcBuilt ) {
    : ~ GkcMade m ( __gkc_unmade )
    : ( Arc GkcBuilt ) hit ( __gkc_dev_check kit c kname ident tagged mk nblocks block m )
    ? == 0 ( string_len . m src ) { ^ hit } {}
    ^ ( __gkc_store . m idx ( arc_new [GkcBuilt] @ GkcBuilt { ( string_clone . m key ) ( string_clone . m src ) ( string_clone . m ename ) . m shfl } ) )
}

@ __gkc_whole_warps → String { ^ ( __gkc_why `a kernel with a warp shuffle runs in blocks of whole warps (a multiple of 32 threads)` `` ) }

// The kernel found; none when it is refused, or when it was built now (`m`).
@ __gkc_dev_check GpuKit kit inout GkCall c s kname s ident b tagged ( @ String ) mk i nblocks i block inout GkcMade m → ( Arc GkcBuilt ) {
    = . c err ( string_new )
    ? | | < nblocks 0 < block 1 > block 1024 { = . c err ( __gkc_why `launch shape (0 or more blocks of 1 to 1024 threads)` `` ) ^ ( __gkc_none ) } {}
    // (the name leads the key: checked before it goes in, as a binding's
    // name is when it is bound)
    ? ( __gkc_ident kname ) {} { = . c err ( __gkc_why `kernel name` kname ) ^ ( __gkc_none ) }
    : i nb ( vec_len [String] . c names )
    // (sized once: the key is built on every launch)
    : ~ String key ( string_with_cap + + ( nurl_str_len kname ) ( nurl_str_len ident ) + 32 * nb 24 )
    ( string_push_char key 68 )
    ( string_push_str key kname )
    // (a body that reads a device buffer with LD4 or LDQ: the buffers'
    // alignments join the key — a tagged one is asked once, and remembered)
    : ~ String made ( string_new )
    : ~ b asked F
    : i wide ? tagged ( __gkc_tag_reads kname ident mk made asked ) ( __gkc_wide_reads ident )
    : b ld4 != 0 & wide 1
    : b ldq != 0 & wide 2
    : ~ i k 0
    ~ < k nb {
        : s nm ( string_data ( vec_at [String] . c names k ) )
        : i kd ( vec_at [i] . c kinds k )
        ? | | | | | == kd 8 == kd 9 == kd 12 == kd 13 == kd 14 | | == kd 4 == kd 5 == kd 15 {} { = . c err ( __gkc_why `gk_run_checked_dev takes device buffers and scalars` nm ) ^ ( __gkc_none ) }
        ( string_push_char key 1 ) ( string_push_str key nm ) ( string_push_char key + 48 kd )
        ? | | | | | == kd 8 == kd 9 == kd 12 == kd 13 == kd 14 == kd 15 {
            ? ( __gkc_live c k ) {} { = . c err ( __gkc_why `an empty or failed device buffer` nm ) ^ ( __gkc_none ) }
            ? ( __gkc_ondev kit c k ) {} { = . c err ( __gkc_why `a buffer on another device than the kit's` nm ) ^ ( __gkc_none ) }
            ( string_push_char key ( __gkc_dtch c k ) )
            // (an alignment matters only to LD4 — and differs from process
            // to process, which would rename a kernel a static build links)
            ? & ld4 | == kd 8 == kd 9 { ( string_push_char key ? ( __gkc_aligned4 c k ) 97 117 ) } {}
            ? & ldq | == kd 13 == kd 14 { ( string_push_char key ? ( __gkc_alignedq c k ) 97 117 ) } {}
        } {}
        // What the kernel only reads stays put while it runs: no buffer it
        // writes overlaps it.
        ? | | | == kd 8 == kd 12 == kd 13 == kd 15 {
            : ~ i lo 0
            : ~ i hi 0
            ( __gkc_drange c k lo hi )
            : ~ i j 0
            ~ < j nb {
                ? | == ( vec_at [i] . c kinds j ) 9 == ( vec_at [i] . c kinds j ) 14 {
                    // (pieces come and go: which memory they are is not known
                    // here, only that it is page-locked)
                    ? & == kd 15 ( _gk_mem_pinned ? == ( vec_at [i] . c kinds j ) 9 . ( __gkc_dbuf c j ) mem . ( __gkc_bbuf c j ) mem ) { = . c err ( __gkc_why `a kernel that reads pieces writes to no page-locked memory` ( string_data ( vec_at [String] . c names j ) ) ) ^ ( __gkc_none ) } {}
                    : ~ i lo2 0
                    : ~ i hi2 0
                    ( __gkc_drange c j lo2 hi2 )
                    ? & < lo hi2 < lo2 hi { = . c err ( __gkc_why `a buffer the kernel reads overlaps one it writes` nm ) ^ ( __gkc_none ) } {}
                } {}
                = j + j 1
            }
        } {}
        = k + k 1
    }
    // narrow: every buffer holds 1 to 2^32 − 1 elements (no list built:
    // this runs on every launch)
    : ~ b narrow T
    = k 0
    ~ < k nb {
        : i kd ( vec_at [i] . c kinds k )
        : ~ i ln 1
        ? | == kd 8 == kd 9 { = ln . ( __gkc_dbuf c k ) n } {}
        ? == kd 12 { = ln . ( __gkc_hbuf c k ) n } {}
        ? | | == kd 13 == kd 14 == kd 15 { = ln . ( __gkc_bbuf c k ) n } {}
        ? | == ln 0 > ln 4294967295 { = narrow F } {}
        ? . c exact { ( string_push_char key 4 ) ( string_push_int key ln ) } {}
        = k + k 1
    }
    ( string_push_char key ? narrow 110 119 )
    ( string_push_char key 3 ) ( string_push_int key block )
    ( string_push_char key ? tagged 5 2 ) ( string_push_str key ident )
    : ~ i idx -1
    : ~ ( Arc GkcBuilt ) hit ( __gkc_lookup ( string_data key ) idx )
    ? == 0 ( string_len . ( arc_get [GkcBuilt] hit ) src ) {
        // (Checked once: the key holds the name, so a hit had it checked.)
        ? ( __gkc_name_ok kname ) {} { = . c err ( __gkc_why `kernel name` kname ) ^ ( __gkc_none ) }
        : String bstr ? asked made ( mk )
        : s body ( string_data bstr )
        // (a tag that stood for a body without such reads, and now for one
        // with them: the key does not hold what its check would rest on)
        ? != 0 & ( __gkc_wide_reads body ) - 3 wide { = . c err ( __gkc_why `one tag for two bodies` ident ) ^ ( __gkc_none ) } {}
        : ( Vec String ) toks ( __gkc_toks body )
        : ~ ( Vec String ) shn ( vec_new [String] )
        : ~ ( Vec i ) sht ( vec_new [i] )
        : ~ ( Vec i ) shz ( vec_new [i] )
        = . c err ( __gkc_shared toks shn sht shz )
        ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        : ~ String bufs ( string_new )
        : ~ String outs ( string_new )
        : ~ String wbufs ( string_new )
        : ~ String f4bufs ( string_new )
        : ~ String qbufs ( string_new )
        = k 0
        ~ < k nb {
            : s nm ( string_data ( vec_at [String] . c names k ) )
            ? ( __gkc_name_ok nm ) {} { = . c err ( __gkc_why `binding name` nm ) ^ ( __gkc_none ) }
            : i kd ( vec_at [i] . c kinds k )
            ? | | | | | == kd 8 == kd 9 == kd 12 == kd 13 == kd 14 == kd 15 { ( string_push_char bufs 32 ) ( string_push_str bufs nm ) } {}
            ? | == kd 9 == kd 14 { ( string_push_char outs 32 ) ( string_push_str outs nm ) } {}
            ? | | == kd 13 == kd 14 == kd 15 { ( string_push_char wbufs 32 ) ( string_push_str wbufs nm ) } {}
            ? & | == kd 8 == kd 9 ( __gkc_aligned4 c k ) { ( string_push_char f4bufs 32 ) ( string_push_str f4bufs nm ) } {}
            ? ( __gkc_alignedq c k ) { ( string_push_char qbufs 32 ) ( string_push_str qbufs nm ) } {}
            = k + k 1
        }
        = k 0
        ~ < k ( vec_len [String] shn ) {
            : s sn ( string_data ( vec_at [String] shn k ) )
            ? ( __gkc_word_in ( string_data bufs ) sn ) { = . c err ( __gkc_why `a shared array named like a binding` sn ) ^ ( __gkc_none ) } {}
            ( string_push_char bufs 32 ) ( string_push_str bufs sn )
            ( string_push_char outs 32 ) ( string_push_str outs sn )
            // (a float shared array of whole groups of four is aligned for LD4)
            : i shzk ( vec_at [i] shz k )
            ? & == 1 ( vec_at [i] sht k ) & >= shzk 4 == % shzk 4 0 { ( string_push_char f4bufs 32 ) ( string_push_str f4bufs sn ) } {}
            = k + k 1
        }
        : ~ ( Vec String ) lcn ( vec_new [String] )
        : ~ ( Vec i ) lct ( vec_new [i] )
        : ~ ( Vec i ) lcz ( vec_new [i] )
        = . c err ( __gkc_add_locals toks lcn lct lcz bufs outs )
        ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        // windows look into the device buffers (f64 / f32 / i64), the half
        // buffers and the byte buffers
        : ~ String devs ( string_new )
        = k 0
        ~ < k nb {
            : i kd ( vec_at [i] . c kinds k )
            ? | | | | == kd 8 == kd 9 == kd 12 == kd 13 == kd 14 { ( string_push_char devs 32 ) ( string_push_str devs ( string_data ( vec_at [String] . c names k ) ) ) } {}
            = k + k 1
        }
        // (and the shared arrays: a tile's rows and columns checked apart)
        = k 0
        ~ < k ( vec_len [String] shn ) { ( string_push_char devs 32 ) ( string_push_str devs ( string_data ( vec_at [String] shn k ) ) ) = k + k 1 }
        : ~ ( Vec String ) wn ( vec_new [String] )
        : ~ ( Vec String ) wb ( vec_new [String] )
        : ~ ( Vec i ) wd ( vec_new [i] )
        = . c err ( __gkc_windows toks ( string_data devs ) ( string_data bufs ) wn wb wd )
        ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        = k 0
        ~ < k ( vec_len [String] wn ) {
            ( string_push_char bufs 32 ) ( string_push_str bufs ( string_data ( vec_at [String] wn k ) ) )
            ? ( __gkc_word_in ( string_data outs ) ( string_data ( vec_at [String] wb k ) ) ) { ( string_push_char outs 32 ) ( string_push_str outs ( string_data ( vec_at [String] wn k ) ) ) } {}
            // (a 1-D window into a byte buffer is read a word at a time too)
            ? & == 1 ( vec_at [i] wd k ) ( __gkc_word_in ( string_data wbufs ) ( string_data ( vec_at [String] wb k ) ) ) { ( string_push_char wbufs 32 ) ( string_push_str wbufs ( string_data ( vec_at [String] wn k ) ) ) } {}
            = k + k 1
        }
        : ~ ( Vec i ) inits ( vec_new [i] )
        : ~ String w2s ( string_new )
        : ~ String w3s ( string_new )
        = k 0
        ~ < k ( vec_len [String] wn ) {
            ? == 2 ( vec_at [i] wd k ) { ( string_push_char w2s 32 ) ( string_push_str w2s ( string_data ( vec_at [String] wn k ) ) ) } {}
            ? == 3 ( vec_at [i] wd k ) { ( string_push_char w3s 32 ) ( string_push_str w3s ( string_data ( vec_at [String] wn k ) ) ) } {}
            = k + k 1
        }
        = . c err ( __gkc_check body ( string_data bufs ) ( string_data outs ) ( string_data wbufs ) ( string_data f4bufs ) ( string_data qbufs ) ( string_data w2s ) ( string_data w3s ) inits )
        ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        : b coop ( __gkc_coop toks )
        ? coop {
            = . c err ( __gkc_sync_check toks ( string_data outs ) )
            ? > ( string_len . c err ) 0 { ^ ( __gkc_none ) } {}
        } {}
        ? < idx 0 { = idx ( __gkc_reserve ( string_data key ) kname ) } {}
        : String en ( __gkc_entry idx )
        : String b2 ( __gkc_with_inits body inits )
        : String nsrc ( __gkc_source_dev c ( string_data en ) ( string_data b2 ) shn sht shz coop narrow lcn lct lcz block wn wb wd )
        ? & ( __gkc_shfl toks ) != 0 % block 32 { = . c err ( __gkc_whole_warps ) ^ ( __gkc_none ) } {}
        = m @ GkcMade { idx key nsrc en ( __gkc_shfl toks ) }
        ^ hit
    } {}
    ? & . ( arc_get [GkcBuilt] hit ) shfl != 0 % block 32 { = . c err ( __gkc_whole_warps ) ^ ( __gkc_none ) } {}
    ^ hit
}

// The argument words of a block launch over `c`'s bindings, in the
// kernel's parameter order (a buffer: its address, then its length).
@ __gkc_dev_args GkCall c → ( Vec i ) {
    : i nb ( vec_len [String] . c names )
    : ~ i k 0
    : ~ ( Vec i ) args ( vec_with_cap [i] + * 2 nb 1 )
    ~ < k nb {
        : i kd ( vec_at [i] . c kinds k )
        ? | == kd 8 == kd 9 {
            : GkBuf bk ( __gkc_dbuf c k )
            ( vec_push [i] args ( gk_arg_dev bk ) )
            ( vec_push [i] args ( gpu_arg_i64 . bk n ) )
        } ? == kd 12 {
            : GkHBuf hk ( __gkc_hbuf c k )
            ( vec_push [i] args . hk dptr )
            ( vec_push [i] args ( gpu_arg_i64 . hk n ) )
        } ? | | == kd 13 == kd 14 == kd 15 {
            : GkBBuf qk ( __gkc_bbuf c k )
            ( vec_push [i] args . qk dptr )
            ( vec_push [i] args ( gpu_arg_i64 . qk n ) )
        } { ( vec_push [i] args ( gpu_arg_i64 ( vec_at [i] . c slots k ) ) ) }
        = k + k 1
    }
    ( vec_push [i] args ( gpu_arg_i64 0 ) )
    ^ args
}

// Is a table of pieces among them?
@ __gkc_pieces ( Vec GkBBuf ) qb → b {
    : ~ i k 0
    ~ < k ( vec_len [GkBBuf] qb ) { ? . ( vec_at [GkBBuf] qb k ) tab { ^ T } {} = k + k 1 }
    ^ F
}

// What the bindings' buffers are for a graph to hold (gpu_launch_held): none
// when no graph is being captured on the kit's device.
@ __gkc_held GpuKit kit ( Vec GkBuf ) db ( Vec GkHBuf ) hb ( Vec GkBBuf ) qb → ?( Vec GpuRes ) {
    ? ( gpu_recording ( gk_gpu kit ) ) {} { ^ @ ?( Vec GpuRes ) { F } }
    : ~ ( Vec GpuRes ) keep ( vec_new [GpuRes] )
    : ~ i k 0
    ~ < k ( vec_len [GkBuf] db ) { ( _gk_mem_keep . ( vec_at [GkBuf] db k ) mem keep ) = k + k 1 }
    = k 0
    ~ < k ( vec_len [GkHBuf] hb ) { ( _gk_mem_keep . ( vec_at [GkHBuf] hb k ) mem keep ) = k + k 1 }
    = k 0
    ~ < k ( vec_len [GkBBuf] qb ) { ( _gk_mem_keep . ( vec_at [GkBBuf] qb k ) mem keep ) = k + k 1 }
    ^ @ ?( Vec GpuRes ) { T keep }
}

// SAFETY: the kernel was built from a checked body for these very bindings, on
// this kit's device; its words are their addresses and lengths. The buffers are
// device memory that is freed only behind the kernels that run (cuda_free,
// cuda_host_unregister), and a graph holds them (__gkc_held).
unsafe @ __gkc_run_g GpuKit kit inout GkCall c s kname s ident b tagged ( @ String ) mk i nblocks i block → b {
    : ( Arc GkcBuilt ) hit ( __gkc_dev_build_g kit c kname ident tagged mk nblocks block )
    : GkcBuilt hb ( arc_get [GkcBuilt] hit )
    ? == 0 ( string_len . hb src ) { ^ F } {}
    : ( Vec i ) args ( __gkc_dev_args c )
    ? == nblocks 0 { ^ T } {}
    ^ ( _gk_run_held kit ( string_data . hb src ) ( string_data . hb ename ) nblocks block args ( __gkc_held kit . c db . c hb . c qb ) ( __gkc_pieces . c qb ) )
}

@ gk_run_checked_dev GpuKit kit inout GkCall c s kname s body i nblocks i block → b {
    ^ ( __gkc_run_g kit c kname body F \ → String { ^ ( string_from body ) } nblocks block )
}

// gk_run_checked_dev with the body made only when it is not cached yet:
// the cache entry is keyed by `tag` — with the bindings, their kinds and
// (gk_call_exact) lengths and the block size, as always — in place of the
// body, and `mk` makes the body the first time that key is seen. A
// wrapper that generates a kernel per shape passes the shape as the tag
// and builds the source once rather than on every launch (with the body
// in the key, a conv2d launch copied and hashed four kilobytes of it).
//
// The tag must determine the body: a second body under the same tag runs
// as the first. Memory safety does not rest on it — whatever runs was
// checked against these very bindings (a second body that reads with LD4
// or LDQ where the first did not is refused).
@ gk_run_checked_dev_tagged GpuKit kit inout GkCall c s kname s tag ( @ String ) mk i nblocks i block → b {
    ^ ( __gkc_run_g kit c kname tag T mk nblocks block )
}

// ── Recorded launches ─────────────────────────────────────────────────
//
// A program that launches the same kernels over the same buffers again
// and again — an autograd tape replayed every training step — need not
// check, build and bind them every time. gk_record_dev does all of
// gk_run_checked_dev but the launch, and keeps what it built: the kernel,
// the argument words, and a share of every buffer bound (so the buffers
// live as long as the record), on the kit it was made for. gk_replay then
// only launches — no binding names, no cache key, no argument building.
// A record is `raw`: its argument words are addresses, so only gpukit
// makes one.
raw : GkLaunch {
    GpuKit kit
    ( Arc GkcBuilt ) built
    ( Vec i ) args
    ( Vec GkBuf ) hold
    ( Vec GkHBuf ) holdh
    ( Vec GkBBuf ) holdq
    ( Vec String ) snames  // the scalars, by name …
    ( Vec i ) sword  // … and the argument word each one is
    GpuKernel kernel
    i slot  // its slot in the kit's cache, for the profiler's counts
    i nblocks
    i block
    b ok
}

// A record that launches nothing (gk_replay answers F).
// SAFETY: not ok, so never launched.
unsafe @ gk_launch_none GpuKit kit → GkLaunch {
    ^ @ GkLaunch { ( GpuKit_share kit ) ( __gkc_none ) ( vec_new [i] ) ( vec_new [GkBuf] ) ( vec_new [GkHBuf] ) ( vec_new [GkBBuf] ) ( vec_new [String] ) ( vec_new [i] ) ( gpu_kernel_none ) -1 0 1 F }
}

@ gk_launch_ok GkLaunch l → b { ^ . l ok }

// Check `body` against `c`'s bindings and build it, as gk_run_checked_dev
// does, and record the launch instead of making it: a record that is not
// ok (gk_checked_error c says why) when it would have answered F.
@ gk_record_dev GpuKit kit inout GkCall c s kname s body i nblocks i block → GkLaunch {
    ^ ( __gkc_record_g kit c kname body F \ → String { ^ ( string_from body ) } nblocks block )
}

// gk_record_dev with the body made only when it is not cached yet: `tag`
// stands for it, as in gk_run_checked_dev_tagged. For a program that
// records its launches anew each round over other buffers and generates
// their kernels: the source is built once, not on every launch.
@ gk_record_dev_tagged GpuKit kit inout GkCall c s kname s tag ( @ String ) mk i nblocks i block → GkLaunch {
    ^ ( __gkc_record_g kit c kname tag T mk nblocks block )
}

// The slot of a built kernel in the kit's cache (compiled on first use), -1
// when it does not compile. A kit's cache only grows, so the slot stays
// this kernel's for as long as the kit lives.
// SAFETY: a GkcBuilt's source is checked, and its name its key's own.
unsafe @ __gkc_slot GpuKit h GkcBuilt hb → i {
    ? ( _gk_ok h ) {} { ^ -1 }
    : ~ GkState kit ( locked_take [GkState] . h st )
    : i slot ( _gk_kernel_slot kit ( arc_get [GkInfo] . h info ) ( string_data . hb src ) ( string_data . hb ename ) )
    ( locked_restore [GkState] . h st kit )
    ^ slot
}

@ __gkc_kernel_at GpuKit h i slot → GpuKernel {
    : GkState kit ( locked_take [GkState] . h st )
    : GpuKernel kn ( _gk_slot_kernel kit slot )
    ( locked_restore [GkState] . h st kit )
    ^ kn
}

// SAFETY: as gk_run_checked_dev, and the record holds the kernel and every
// buffer its words name.
unsafe @ __gkc_record_g GpuKit kit inout GkCall c s kname s ident b tagged ( @ String ) mk i nblocks i block → GkLaunch {
    : ( Arc GkcBuilt ) hit ( __gkc_dev_build_g kit c kname ident tagged mk nblocks block )
    ? == 0 ( string_len . ( arc_get [GkcBuilt] hit ) src ) { ^ ( gk_launch_none kit ) } {}
    : ~ ( Vec GkBuf ) hold ( vec_new [GkBuf] )
    : ~ i k 0
    ~ < k ( vec_len [GkBuf] . c db ) { ( vec_push [GkBuf] hold ( vec_at [GkBuf] . c db k ) ) = k + k 1 }
    : ~ ( Vec GkHBuf ) holdh ( vec_new [GkHBuf] )
    = k 0
    ~ < k ( vec_len [GkHBuf] . c hb ) { ( vec_push [GkHBuf] holdh ( vec_at [GkHBuf] . c hb k ) ) = k + k 1 }
    : ~ ( Vec GkBBuf ) holdq ( vec_new [GkBBuf] )
    = k 0
    ~ < k ( vec_len [GkBBuf] . c qb ) { ( vec_push [GkBBuf] holdq ( vec_at [GkBBuf] . c qb k ) ) = k + k 1 }
    : GkcBuilt hb ( arc_get [GkcBuilt] hit )
    : i slot ( __gkc_slot kit hb )
    ? < slot 0 { = . c err ( __gkc_why `the kernel did not compile` `` ) ^ ( gk_launch_none kit ) } {}
    // where each scalar sits among the argument words (__gkc_dev_args: two
    // words per buffer, one per scalar)
    : ~ ( Vec String ) snames ( vec_new [String] )
    : ~ ( Vec i ) sword ( vec_new [i] )
    : ~ i wd 0
    = k 0
    ~ < k ( vec_len [String] . c names ) {
        : i kd ( vec_at [i] . c kinds k )
        ? | | | | | == kd 8 == kd 9 == kd 12 == kd 13 == kd 14 == kd 15 { = wd + wd 2 } {
            ( vec_push [String] snames ( string_from ( string_data ( vec_at [String] . c names k ) ) ) )
            ( vec_push [i] sword wd )
            = wd + wd 1
        }
        = k + k 1
    }
    ^ @ GkLaunch { ( GpuKit_share kit ) hit ( __gkc_dev_args c ) hold holdh holdq snames sword ( __gkc_kernel_at kit slot ) slot nblocks block T }
}

// Give scalar `name` of a recorded launch a new value — a decoder's
// position, a loop count the host advances between replays. F when the
// record has no such scalar. Any value is safe: a scalar is never an
// address, and every index the kernel forms from it is still checked
// against the buffers the record holds.
// SAFETY: the word is a scalar's (__gkc_launch_scalar), never an address's.
unsafe @ gk_launch_set_i64 inout GkLaunch l s name i x → b {
    : i k ( __gkc_launch_scalar l name )
    ? < k 0 { ^ F } {}
    ( vec_put [i] . l args k x )
    ^ T
}

@ gk_launch_set_f64 inout GkLaunch l s name f x → b { ^ ( gk_launch_set_i64 l name ( f64_to_bits x ) ) }

// Launch `nblocks` blocks from now on (the block size was built in). F
// when nblocks is negative.
// SAFETY: every index a kernel forms is checked, whatever the block.
unsafe @ gk_launch_set_blocks inout GkLaunch l i nblocks → b {
    ? < nblocks 0 { ^ F } {}
    = . l nblocks nblocks
    ^ T
}

@ __gkc_launch_scalar GkLaunch l s name → i {
    : ~ i k 0
    ~ < k ( vec_len [String] . l snames ) {
        ? ( nurl_str_eq ( string_data ( vec_at [String] . l snames k ) ) name ) { ^ ( vec_at [i] . l sword k ) } {}
        = k + k 1
    }
    ^ -1
}

// Make a recorded launch again, on the kit it was recorded for. F when the
// record is not ok, or on a device error.
// SAFETY: the record's own kernel and words, which nobody else writes, and it
// holds what they name (a graph does too).
unsafe @ gk_replay GkLaunch l → b {
    ? . l ok {} { ^ F }
    ? == . l nblocks 0 { ^ T } {}
    ^ ( _gk_launch . l kit . l slot . l kernel . l nblocks . l block . l args ( __gkc_held . l kit . l hold . l holdh . l holdq ) ( __gkc_pieces . l holdq ) )
}

// (Last: dev.nu's ops are written over GkCall.)
$ `dev.nu`
