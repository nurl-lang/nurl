// stdlib/core/string.nu — owned growable String, backed by Vec[u].
//
// String is an opaque handle whose underlying storage is a `Vec[u]`
// growable byte buffer. The handle is value-passed; mutations flow
// through the inner Vec's ctl pointer just like Vec[A] itself, so
// aliasing semantics match Vec.
//
// Layout: `String { s ctl }` — same single-i8* shape as `Vec[u]`. The
// `ctl` field points to the same 24-byte control block (`{data, len, cap}`)
// that vec_with_cap[u] allocates. We view it as a Vec[u] inside this
// module via the private `__sbuf` helper; outside this module the type
// is opaque.
//
// Invariants the implementation maintains:
//   1. cap >= len + 1                 (always room for a trailing NUL)
//   2. data[len] == 0  between ops    (so `string_data` returns C-safe s)
//
// `_string_seal` enforces the invariant after every mutation. NUL bytes
// inside [0, len) are stored verbatim (Vec[u] doesn't truncate); only
// `string_data`'s C-string consumers see truncation at the first inner
// NUL, which is the contract of every NUL-terminated API.
//
//   ( string_new )             → String      empty
//   ( string_from raw )        → String      copy of raw i8*
//   ( string_len s )           → i           byte length
//   ( string_data s )          → s           a view of s's bytes (null-terminated), valid while s is unchanged
//   ( string_get s idx )       → i           byte at index (0 out of range)
//   ( string_push_char s c )   → v           append one byte
//   ( string_push_str s raw )  → v           append raw i8*
//   ( string_push_bytes s src n ) → v        append n raw bytes (no strlen)
//   ( string_append s t )      → v           append all of t, NULs included
//   ( string_push_int s n )    → v           append decimal integer
//   ( string_clear s )         → v           reset to empty
//   ( string_free s )          → v           release buffer, invalidates handle
//   ( string_eq a b )          → b           content equality
//
//   ( string_with_cap n )      → String      empty, cap-preallocated
//   ( string_from_vec bytes )  → String      takes a ( Vec u ) over, no copy
//   ( string_unstash kind )    → String      empty, from the per-thread stash
//   ( string_stash kind s max ) → v          empty s and park it there
//   ( string_unstash_bytes kind p n ) → String  string_unstash holding p[0..n)
//   ( string_set_bytes s p n ) → v           replace the bytes with p[0..n)
//   ( string_clone s )         → String      independent deep copy
//   ( string_concat a b )      → String      new owned concatenation
//   ( string_starts_with s p ) → b           prefix check
//   ( string_ends_with s p )   → b           suffix check
//   ( string_contains s n )    → b           substring check
//   ( string_substr s from len ) → String    owned copy of [from, from+len)
//   ( string_to_int s )        → ! i ParseErr  strict decimal parse with sign
//   ( slice_to_int b )         → ! i ParseErr  …of the bytes a ( Slice u ) views
//   ( string_to_float s )      → ?f            strict decimal float
//   ( string_index_of s p )    → ?i            byte index of first occurrence
//   ( string_split s sep )     → ( Vec String ) split on sep occurrences

$ `stdlib/core/errors.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/char.nu`
// Note: do NOT include stdlib/std/bytes.nu here. bytes.nu depends on
// String (e.g. `bytes_to_str → String`); a circular include would force
// the compiler to reference %String before its body is emitted. We keep
// this module self-contained on Vec[u] primitives only.

// ── nurl_str_* / nurl_memcmp_lex / nurl_memmem_range / ─────────────
//    nurl_parse_int_range — direct libc FFI. `strlen` / `strcmp` /
//    `strncmp` / `strstr` / `memcmp` / `memmem` / `atoll` / `atof` /
//    `memcpy` / `strdup` are declared globally by the nurlc preamble,
//    so call sites don't need a per-file `&`-FFI declaration.

@ nurl_memcmp_lex * u a i la * u b i lb → i {
    : i n ? < la lb la lb
    ? > n 0 {
        : i c # i ( memcmp a b n )
        ? != c 0 { ^ ? < c 0 -1 1 } {}
    } {}
    ? < la lb { ^ -1 } {}
    ? > la lb { ^ 1 } {}
    ^ 0
}

@ nurl_str_len s str → i {
    ^ ( strlen str )
}

// (Most texts asked about differ in their first byte, and a program that asks
// after one literal after another gets there with no call.)
@ nurl_str_eq s a s b → i {
    ? != ( nurl_str_get a 0 ) ( nurl_str_get b 0 ) { ^ 0 } {}
    : i c # i ( strcmp a b )
    ^ ? == c 0 1 0
}

@ nurl_str_cmp s a s b → i {
    : i c # i ( strcmp a b )
    ? < c 0 { ^ -1 } {}
    ? > c 0 { ^ 1 } {}
    ^ 0
}

// The integer at the start of `str`: white space (space, \t \n \v \f \r)
// skipped, an optional sign, then the decimal digits up to the first byte
// that is not one; 0 when there are none. A value outside i64's range
// saturates to the nearer end — what glibc's, musl's and the Windows CRT's
// `atoll` answer. It was `atoll`, which ISO C leaves undefined there and
// the unikernel's nolibc wrapped, on text read off the network (a
// Content-Length, a cookie's Max-Age, a JSON number): one meaning on every
// target now (AGORA-1170). Every read is at or before the text's NUL — the
// NUL is no white space, sign or digit, so each scan stops on it — and the
// digits stop being read once the value has saturated.
@ nurl_str_to_int s str → i {
    // (A null string reads as the empty one: what `getenv` says of a name not set.)
    ? == # i str 0 { ^ 0 } {}
    : *u p # *u str
    : ~ i k 0
    : ~ i c & # i . p k 255
    ~ | == c 32 & >= c 9 <= c 13 { = k + k 1 = c & # i . p k 255 }
    : b neg == c 45
    ? | neg == c 43 { = k + k 1 = c & # i . p k 255 } {}
    // The value accumulates negated: i64's least value has no positive
    // counterpart. `lim` is that value divided by ten.
    : i lim - 0 922337203685477580
    : ~ i acc 0
    : ~ b sat F
    ~ & ! sat & >= c 48 <= c 57 {
        : i d - c 48
        ? | < acc lim & == acc lim > d 8 { = sat T } {
            = acc - * acc 10 d
            = k + k 1
            = c & # i . p k 255
        }
    }
    : i imax 9223372036854775807
    ? sat { ^ ? neg - - 0 imax 1 imax } {}
    ? neg { ^ acc } {}
    // (2^63 itself, accumulated as i64's least value, is past the top)
    ? < acc - 0 imax { ^ imax } {}
    ^ - 0 acc
}

// String → f64, the lenient form: leading whitespace is skipped and
// anything that is not a number reads as 0.0. Goes through
// `nurl_fast_atof`, not libc `atof`, so the answer does not depend on
// the process locale (LC_NUMERIC=de_DE makes `atof` read "3.14" as 3),
// is correctly rounded on every platform rather than only where libc
// happens to be, and exists on a target with no libc. Hexadecimal
// floats are the one thing `atof` takes and this does not.
// stdlib/std/float.nu's `float_parse` is the checking version.
@ nurl_str_to_float s str → f {
    : ( Slice u ) str_v ( slice_of_str str )
    : i n ( strlen str )
    : ~ i k 0
    : ~ b stop F
    ~ & < k n ! stop {
        : i c ( slice_byte str_v k )
        ? || || == c 32 == c 9 || == c 10 == c 13 { = k + k 1 } { = stop T }
    }
    ^ ( nurl_fast_atof # s + # i str k - n k )
}

@ nurl_str_starts s str s prefix → i {
    : i n ( strlen prefix )
    : i c # i ( strncmp str prefix n )
    ^ ? == c 0 1 0
}

@ nurl_str_find s haystack s needle → i {
    : s p # s ( strstr haystack needle )
    ? == # i p 0 { ^ -1 } {}
    ^ - # i p # i haystack
}

// The first `needle` at or after byte `from` of `haystack`, as an index
// into `haystack`; -1 when there is none, or `from` is outside
// [0, len]. Every call measures the haystack first, as an `s` has no length:
// a loop over all the matches in a long text asks slice_find_bytes, which
// reads from `from` on alone.
@ nurl_str_find_from s haystack i from s needle → i {
    ? | < from 0 > from ( strlen haystack ) { ^ -1 } {}
    : s p # s ( strstr # s + # i haystack from needle )
    ? == # i p 0 { ^ -1 } {}
    ^ - # i p # i haystack
}

@ nurl_str_ends s str s suffix → i {
    : i slen ( strlen str )
    : i plen ( strlen suffix )
    ? > plen slen { ^ 0 } {}
    : i off - slen plen
    : *u sp # *u str
    : s base # s + # i sp off
    : i c # i ( memcmp base suffix plen )
    ^ ? == c 0 1 0
}

@ nurl_memmem_range * u hay i hlen * u needle i nlen → i {
    ? | < hlen 0 < nlen 0 { ^ -1 } {}
    ? == nlen 0 { ^ 0 } {}
    ? > nlen hlen { ^ -1 } {}
    : s p # s ( memmem hay hlen needle nlen )
    ? == # i p 0 { ^ -1 } {}
    ^ - # i p # i hay
}

// ── allocation-style ops ───────────────────────────────────────────
// Direct malloc + memcpy through the preamble libc declarations.
// `malloc` / `memcpy` already declared globally; no `&`-FFI needed.

// Return byte at index `idx` (0 if out of range). `& 255` masks the
// sign-extension that `# i u` introduces — caller gets 0..255.
//
// COST: a loop that walks a binding made outside it measures each byte
// once; a new value given to the binding, or a call handed its address (it
// takes it `inout`, say), starts the measuring over. A one-off read measures
// `str` from its start to `idx`, and so does every read in a loop of a field
// path, a call's result, an `inout` parameter, a binding whose address is
// kept somewhere (by a closure, say), or in `unsafe` code: there, measure
// once and read the view —
// `: ( Slice u ) v ( slice_of_str str )`, then `( slice_byte v i )`
// (stdlib/core/slice.nu: O(1), safe, 0 outside the string like this).
@ nurl_str_get s str i idx → i {
    // The byte at `idx` is in range exactly when no NUL comes before it:
    // measure that far, not the whole string — a per-byte read in a loop
    // the optimiser cannot hoist strlen out of (one that also writes) was
    // quadratic in the string's length.
    ? < idx 0 { ^ 0 } {}
    : i n ( strnlen str + idx 1 )
    ? >= idx n { ^ 0 } {}
    : *u p # *u str
    : u b . p idx
    ^ & # i b 255
}

// O(1) sibling of `nurl_str_get`: the caller passes the length it
// already knows, so no strlen runs. Identical contract otherwise —
// returns 0 when `idx` falls outside [0, len), which is what parsers
// rely on when they read one or two bytes past the cursor.
//
// This is the raw form of the read scan loops want, for `unsafe` code
// that already holds the pointer and its length. `nurl_str_get` re-runs
// strlen per call, and in any loop that also writes (i.e. every parser)
// LLVM cannot hoist that strlen out, so the loop is quadratic — measured
// 120 µs vs 11 µs over a 4 KB input, and the gap grows with the input.
// Safe code reads the same way through `slice_of_str` + `slice_byte`,
// whose length cannot lie:
//
//   : ( Slice u ) v ( slice_of_str src )
//   ~ < k ( slice_len [u] v ) { : i c ( slice_byte v k ) … }
@ nurl_str_at * u str i len i idx → i {
    ? | < idx 0 >= idx len { ^ 0 } {}
    : *u p # *u str
    : u b . p idx
    ^ & # i b 255
}

// Concatenate two strings; result is heap-allocated, NUL-terminated. An
// empty result is the runtime's shared empty string (runtime_core.c §9a),
// which nurl_free releases like any other, so an empty concatenation or
// slice allocates nothing.
@ nurl_str_cat s a s b → s {
    : i la ( strlen a )
    : i lb ( strlen b )
    ? == 0 + la lb { ^ # s ( nurl_strdup_n a 0 ) } {}
    : s r # s ( nurl_alloc + + la lb 1 )
    ( memcpy r a la )
    : *u rp # *u r
    : *u dst # *u + # i rp la
    ( memcpy # s dst b + lb 1 )
    ^ r
}

// Concatenate three; result is heap-allocated, NUL-terminated.
@ nurl_str_cat3 s a s b s c → s {
    : i la ( strlen a )
    : i lb ( strlen b )
    : i lc ( strlen c )
    ? == 0 + + la lb lc { ^ # s ( nurl_strdup_n a 0 ) } {}
    : s r # s ( nurl_alloc + + + la lb lc 1 )
    ( memcpy r a la )
    : *u rp # *u r
    : *u d2 # *u + # i rp la
    ( memcpy # s d2 b lb )
    : *u d3 # *u + # i rp + la lb
    ( memcpy # s d3 c + lc 1 )
    ^ r
}

// Concatenate four; result is heap-allocated, NUL-terminated. Allocates
// exactly once (the historic C version nested two `cat` calls and
// leaked the intermediates).
@ nurl_str_cat4 s a s b s c s d → s {
    : i la ( strlen a )
    : i lb ( strlen b )
    : i lc ( strlen c )
    : i ld ( strlen d )
    ? == 0 + + + la lb lc ld { ^ # s ( nurl_strdup_n a 0 ) } {}
    : s r # s ( nurl_alloc + + + + la lb lc ld 1 )
    ( memcpy r a la )
    : *u rp # *u r
    : *u d2 # *u + # i rp la
    ( memcpy # s d2 b lb )
    : *u d3 # *u + # i rp + la lb
    ( memcpy # s d3 c lc )
    : *u d4 # *u + # i rp + + la lb lc
    ( memcpy # s d4 d + ld 1 )
    ^ r
}

// Return bytes [start, start+len); result is heap-allocated, NUL-terminated.
// Clamps `start` and `len` into the actual string length, which it has to
// measure as far as start+len: what is cut near the front of a long string
// costs little, what lies far in costs all before it. A loop that cuts a text
// into its lines or words has the text as a slice and takes string_from_slice,
// which measures nothing.
@ nurl_str_slice s str i start i n → s {
    : ~ i st start
    : ~ i k n
    ? < st 0 { = st 0 } {}
    ? < k 0 { = k 0 } {}
    : i room - 9223372036854775807 st
    : i want ? > k room 9223372036854775807 + st k
    : i slen ( strnlen str want )
    ? > st slen { = st slen } {}
    ? > k - slen st { = k - slen st } {}
    : *u sp # *u str
    : *u sat # *u + # i sp st
    ^ # s ( nurl_strdup_n # s sat k )
}

// Parse i64 from byte range [p, p+len). Optional leading '-' / '+',
// then decimal digits; stops on first non-digit. Returns 0 on empty
// or all-non-digit input (callers that need to distinguish "parse
// failure" from "real zero" use int_parse on a NUL-terminated input).
@ nurl_parse_int_range * u p i len → i {
    ? == # i p 0 { ^ 0 } {}
    ? <= len 0 { ^ 0 } {}
    : *u q # *u p
    : ~ i i 0
    : ~ i sign 1
    : u first . q 0
    ? == & # i first 255 45 { = sign -1 = i 1 } {}
    ? == & # i first 255 43 { = i 1 } {}
    : ~ i acc 0
    ~ < i len {
        : u c . q i
        : i ci & # i c 255
        ? | < ci 48 > ci 57 { ^ * acc sign } {}
        = acc + * acc 10 - ci 48
        = i + i 1
    }
    ^ * acc sign
}

// nurl_str_int and nurl_str_float keep their C bodies — str_int
// because moving it would force `$ stdlib/core/string.nu` into 72
// corpus tests that use it transitively; str_float because its digit
// generator (runtime_core §2b) multiplies by 125-bit table entries,
// which needs a 64x64→128 widening multiply NURL has no operator for
// yet.

// Parse f64 from byte range [p, p+len), no NUL needed. This used to
// malloc a scratch buffer, copy the bytes into it and call libc
// `strtod`; `nurl_fast_atof` takes the range directly, is correctly
// rounded, and is 4.5-8.4x faster than strtod even before the copy.
// 0.0 on empty / null input, and on anything that is not a number.
@ nurl_parse_float_range * u p i len → f {
    ^ ( nurl_fast_atof p len )
}

// …the same two over a view (slice_of_str, a CSV cell): its length is its
// own, so a wrong one cannot send the parse past the bytes.
@ slice_parse_int ( Slice u ) b → i { ^ ( nurl_parse_int_range ( slice_data [u] b ) ( slice_len [u] b ) ) }

@ slice_parse_float ( Slice u ) b → f { ^ ( nurl_parse_float_range ( slice_data [u] b ) ( slice_len [u] b ) ) }

: String {
    s ctl
}

// ── Internal: view the underlying ctl block as a Vec[u] handle ─────
// All Vec[u] operations on the returned handle mutate the same heap
// control block that `str` references, so they're observable through
// `str` after the call returns. The struct layout `{ s ctl }` matches
// `Vec[A] { s ctl }` so this is a zero-cost view (one i8* copy).
@ __sbuf String str → ( Vec u ) {
    ^ @ ( Vec u ) { . str ctl }
}

// An empty byte buffer with room for `n` bytes that exist (a copy's source
// and its NUL), as _vec_with_room makes one. A short one lies in its
// handle's own block, the packed layout of string_from_bytes_packed: one
// allocation, not two, and its bytes beside the length that is read before
// them. The block is one of the allocator's sizes (sixteen bytes apart, 8
// past a multiple of them), and what the bytes leave of it is capacity.
// Past 488 bytes the copy outweighs the second block, and a buffer of its
// own can still be grown in place.
inline @ __sbuf_with_room i n → ( Vec u ) {
    ? > n 488 { ^ ( _vec_with_room [u] n ) } {}
    : i cap & + ? > n 1 n 1 15 -16
    : s ctl ( nurl_alloc + 24 cap )
    ( nurl_vctl_set ctl 0 + # i ctl 24 )
    ( nurl_vctl_set ctl 1 0 )
    ( nurl_vctl_set ctl 2 cap )
    ^ @ ( Vec u ) { ctl }
}

// src[0..n) copied to dst, where at least `room` bytes from src on may be
// read and dst has room for n rounded up to sixteen (any String's buffer of
// __sbuf_with_room): a short copy is one or two moves of sixteen bytes and
// no call.
inline @ __sbuf_fill * u dst * u src i n i room → v {
    ? <= # u64 n 16 {
        ? >= room 16 {
            ( nurl_v128_st # s dst ( nurl_v128_ld # s src ) )
            ^
        } {}
    } {}
    ( nurl_memcpy dst src n )
}

// src[0..n) and a NUL in a block of their own, for 0 <= n < 16: most words,
// fields and keys. The block's size is known here and the bytes are one move
// of sixteen: read as they are where `room` bytes from src on may be read,
// else a load of the length that is there.
inline @ __string_short * u src i n i room → String {
    : s ctl ( nurl_alloc 40 )
    : *u dst # *u + # i ctl 24
    ( nurl_vctl_set ctl 0 # i dst )
    ( nurl_vctl_set ctl 1 n )
    ( nurl_vctl_set ctl 2 16 )
    ? >= room 16 { ( nurl_v128_st # s dst ( nurl_v128_ld # s src ) ) } { ( nurl_v128_st # s dst ( nurl_v128_ldn # s src n ) ) }
    = . dst n # u 0
    ^ @ String { ctl }
}

// Append the raw NUL-terminated bytes of `raw` onto str's buffer. Caller
// is responsible for the post-mutation `_string_seal`.
@ __string_append_raw String str s raw → v {
    : ( Vec u ) b ( __sbuf str )
    : i n ( nurl_str_len raw )
    ? > n 0 {
        ( _vec_reserve_more [u] b n )
        : *u src # *u raw
        : *u dst ( vec_data [u] b )
        : i len ( vec_len [u] b )
        : *u dst_at # *u + # i dst len
        ( nurl_memcpy dst_at src n )
        ( vec_set_len [u] b + len n )
    } {}
}

// ── Internal: NUL-terminator discipline ─────────────────────────────
// Ensure cap >= len + 1 and write 0 at data[len]. Call after every
// mutation (push, extend, clear, …) so `string_data` returns a C-safe
// pointer.
@ _string_seal String str → v {
    // Fast path — room for the NUL already (every seal after a push that
    // reserved for it): one store, no view binding and no reserve call.
    // Measured at ~110 instructions a seal before, 14 seals a request in
    // the HTTP server's parse. A view (cap -1) takes the slow path, whose
    // reserve detaches it.
    : s ctl . str ctl
    : i len ( nurl_peek ctl 1 )
    ? > ( nurl_peek ctl 2 ) len {
        : *u q # *u ( nurl_peek ctl 0 )
        = . q len # u 0
        ^
    } {}
    : ( Vec u ) b ( __sbuf str )
    ( _vec_reserve_more [u] b 1 )
    : *u p ( vec_data [u] b )
    : i n ( vec_len [u] b )
    : u zero # u 0
    = . p n zero
}

// ── Constructors ────────────────────────────────────────────────────

@ string_new → String {
    : ( Vec u ) tmp ( __sbuf_with_room 32 )
    : *u p ( vec_data [u] tmp )
    : u zero # u 0
    = . p 0 zero
    ^ @ String { . tmp ctl }
}

// An empty String from the per-thread stash `kind` (core/vec.nu,
// "Recycling"), keeping the buffer a previous String grew; `string_new`
// when the kind has none. `string_stash` is the other end: it empties a
// String and parks it there — released as usual instead when the stash
// is full, or its buffer is past `max` bytes.
// Both are `raw`: a kind belongs to one element type (core/vec.nu,
// "Recycling"), and kind 2 is the HTTP server's header Strings.
// SAFETY: the caller names a kind that only string_stash fills, so the block
// is a String's: length 0, a NUL at data[0], and nobody else's since the
// stash gave it up.
raw @ string_unstash i kind → String {
    : s ctl ( nurl_stash_pop kind )
    ? == # i ctl 0 { ^ ( string_new ) } {}
    // Parked with len 0 and a NUL at data[0] (string_stash).
    ^ @ String { ctl }
}

// SAFETY: the caller names a kind that only Strings go into. `str` is owned
// here; the stash takes its block, which is then forgotten, or refuses it and
// `str` is dropped as usual. A buffer it can hold has room for the NUL
// (capacity ≥ 1).
raw @ string_stash i kind sink String str i max → v {
    : s ctl . str ctl
    : i cap ( nurl_peek ctl 2 )
    // A view, or a buffer worth giving back: an ordinary release. (A
    // packed String parks too: its first growth copies out, as ever.)
    ? | < cap 1 > cap max { ^ } {}
    ( nurl_poke ctl 1 0 )
    : *u p # *u ( nurl_peek ctl 0 )
    = . p 0 # u 0
    ? != 0 ( nurl_stash_push kind ctl ) { ( mem_forget str ) } {}
}

@ string_with_cap i n → String {
    // (Room for the terminating NUL: a count that cannot take one panics.)
    : i want ? > n 0 ( alloc_count_add n 1 ) 1
    : ( Vec u ) tmp ( vec_with_cap [u] want )
    : *u p ( vec_data [u] tmp )
    : u zero # u 0
    = . p 0 zero
    ^ @ String { . tmp ctl }
}

// string_with_cap for a count whose byte size cannot overflow: bytes
// that exist elsewhere (a copy's source, the parts of a concatenation),
// or a small constant. No check, no panic (_vec_with_room).
@ _string_with_room i n → String {
    : ( Vec u ) tmp ( __sbuf_with_room + ? > n 0 n 0 1 )
    : *u p ( vec_data [u] tmp )
    : u zero # u 0
    = . p 0 zero
    ^ @ String { . tmp ctl }
}

@ string_from s raw → String {
    : i n ( nurl_str_len raw )
    : ( Vec u ) tmp ( __sbuf_with_room ? < n 31 32 + n 1 )
    : *u src # *u raw
    : *u dst ( vec_data [u] tmp )
    ( nurl_memcpy dst src n )
    ( vec_set_len [u] tmp n )
    : u zero # u 0
    = . dst n zero
    ^ @ String { . tmp ctl }
}

// Take ownership of an already-malloc'd, NUL-terminated buffer and
// wrap it as a String WITHOUT copying. The caller must NOT touch
// `raw` after the call — the returned String now owns the buffer and
// releases it with itself. (`raw` is a raw pointer: unsafe callers only.)
//
// `raw_cap` is the actual malloc'd size (bytes), typically
// `nurl_str_len raw + 1` for a freshly-read file buffer. Must be
// >= len + 1 so the trailing NUL fits.
//
// Used by fast file I/O paths (CSV / arena loaders) to avoid the
// `nurl_memcpy` over the full content — for a 100 MB CSV that's
// ~33 ms saved per load.
@ string_from_take sink * u raw i raw_cap → String {
    : i n ( nurl_str_len raw )
    : s ctl ( nurl_zalloc 24 )
    ( nurl_poke ctl 0 # i raw )
    ( nurl_poke ctl 1 n )
    ( nurl_poke ctl 2 raw_cap )
    ^ @ String { ctl }
}

// Take an owned C string over as a String, with no copy: what it was
// allocated with holds its bytes and its NUL, so that is the capacity
// (string_from_take's, measured rather than taken on trust). A borrowed
// argument is copied on its way in, as for any `sink`. Null is the
// empty String.
@ string_adopt sink s raw → String {
    ? == # i raw 0 { ^ ( string_new ) } {}
    ^ ( string_from_take # *u raw + ( strlen raw ) 1 )
}

// Take a byte buffer over as a String, with no copy: its buffer becomes
// the String's, grown once only when it has no room for the NUL a String
// keeps after its bytes. For text an encoder built in a ( Vec u ) —
// json_stringify's — and hands on as a String. The Vec is consumed.
// Embedded NULs stay (string_data ends at the first, as for any String).
@ string_from_vec sink ( Vec u ) bytes → String {
    // The String takes a local's ctl, as every constructor here does (a
    // sink parameter's own field in the literal is Agora #257).
    : ( Vec u ) buf bytes
    : i n ( vec_len [u] buf )
    // The push makes the room (and owns a borrowed view's bytes); the
    // length goes back to n, the NUL staying at data[n].
    ( vec_push [u] buf # u 0 )
    : b _ok ( vec_set_len [u] buf n )
    ^ @ String { . buf ctl }
}

// Build an owned String from a raw byte range. `src` is a borrowed
// pointer into another buffer; `n` bytes are copied verbatim and a NUL
// terminator is written at offset n. Faster than building a temporary
// raw `s` and calling `string_from`, because it avoids a strlen scan
// and an extra malloc/free pair.
@ string_from_bytes * u src i n → String {
    ? < # u64 n 16 { ^ ( __string_short src n 0 ) } {}
    : i len ? > n 0 n 0
    : ( Vec u ) tmp ( __sbuf_with_room + len 1 )
    : *u dst ( vec_data [u] tmp )
    ? > len 0 {
        ( nurl_memcpy dst src len )
        ( vec_set_len [u] tmp len )
    } {}
    : u zero # u 0
    = . dst len zero
    ^ @ String { . tmp ctl }
}

// Packed-layout fast constructor: one malloc for `ctl + buf` together
// instead of the two `string_from_bytes` makes. For read-only Strings
// (parsed JSON values, immutable lookup keys, …) this halves the
// per-string alloc count. `vec_free` / `vec_free_with` / `__vec_grow`
// in `core/vec.nu` detect the packed layout by `data == ctl + 24` so
// the lifecycle is byte-identical to a normal String: it can still be
// mutated and grown (growth allocates out into a separate buffer the
// first time), and freed with the standard `string_free`.
//
// Use for known-immutable strings only — the first push or extend
// pays for an unpacking copy. Mutate-heavy paths should keep using
// `string_from_bytes`.
@ string_from_bytes_packed * u src i n → String {
    ? < # u64 n 16 { ^ ( __string_short src n 0 ) } {}
    : i len ? > n 0 n 0
    : i cap + len 1
    : i total + 24 cap
    : s pack ( nurl_alloc total )
    : i data_off + # i pack 24
    : s data # s data_off
    // ctl slot 0 = data ptr, slot 1 = len, slot 2 = cap
    ( nurl_poke pack 0 data_off )
    ( nurl_poke pack 1 len )
    ( nurl_poke pack 2 cap )
    ? > len 0 { ( nurl_memcpy data # s src len ) } {}
    : *u bp # *u data
    : u zero # u 0
    = . bp len zero
    ^ @ String { pack }
}

// The bytes of a window of a byte view, as a fresh owned String in the
// packed layout (`string_from_bytes_packed`: one allocation): the bytes
// `[from, from + n)` of `s`, the window held inside the view as
// `string_substr` holds it inside a string (`from` clamped to `[0, len]`,
// `n` to `[0, len - from]`). A parser's token copied out of the buffer it
// reads, with no raw pointer in the caller (AGORA-1312).
inline @ string_from_slice ( Slice u ) s i from i n → String {
    : i slen ( slice_len [u] s )
    // The window inside the view, as most are: two unsigned compares (a
    // negative `from` or `n` is past every length), and the copy.
    ? & <= # u64 from # u64 slen <= # u64 n # u64 - slen from {
        ^ ( string_from_bytes_packed # *u + # i ( slice_data [u] s ) from n )
    } {}
    : ~ i start from
    ? < start 0 { = start 0 } {}
    ? > start slen { = start slen } {}
    : ~ i k n
    ? < k 0 { = k 0 } {}
    // Against the room left: `start + k` wraps for a length near i64 max.
    ? > k - slen start { = k - slen start } {}
    ^ ( string_from_bytes_packed # *u + # i ( slice_data [u] s ) start k )
}

// Deep copy of `str` into a fresh owned String. The two Strings share
// no storage — mutating or freeing one never affects the other. Embedded
// NUL bytes in [0, len) are preserved verbatim.
//
// This is the stock element-clone for owned-String containers: pass it
// to `vec_clone_with` / `map_clone_with` wrapped in a `\`-closure (NURL
// hands closure values, not @-function names, to higher-order params):
//
//   ( vec_clone_with [String] src \ String s → String { ^ ( string_clone s ) } )
@ string_clone String str → String {
    : ( Vec u ) b ( __sbuf str )
    : i n ( vec_len [u] b )
    : *u src ( vec_data [u] b )
    ^ ( string_from_bytes src n )
}

// ── Inspectors ──────────────────────────────────────────────────────

@ string_len String str → i {
    ^ ( vec_len [u] ( __sbuf str ) )
}

// The String's bytes as a view: its own length, embedded NULs included
// (slice_of_str of string_data would stop at the first NUL and measure
// with strlen). A view of `str`: it ends where `str` changes.
@ string_bytes String str → ( Slice u ) {
    ^ ( slice_from_vec [u] ( __sbuf str ) )
}

@ string_data String str → s {
    ^ # s ( vec_data [u] ( __sbuf str ) )
}

@ string_get String str i idx → i {
    : ?u got ( vec_get [u] ( __sbuf str ) idx )
    ?? got {
        T x → { ^ # i x }
        F _ → { ^ 0 }
    }
}

// Content equality over the FULL byte range [0, len). The lengths are
// compared first, then the bytes — not with `strcmp`, which
// stops at the first embedded NUL and would report two strings equal
// when they differ only after it. `String` stores inner NULs verbatim
// (see the module header), so the comparison has to honour them.
@ string_eq String a String b → b {
    : ( Vec u ) ba ( __sbuf a )
    : ( Vec u ) bb ( __sbuf b )
    : i la ( vec_len [u] ba )
    : i lb ( vec_len [u] bb )
    ? != la lb { ^ F } {}
    ^ != 0 ( nurl_bytes_same # s ( vec_data [u] ba ) # s ( vec_data [u] bb ) la )
}

// ── Bulk emission cursor ────────────────────────────────────────────
//
// `string_push_char` is a call, three `nurl_peek`s and a `nurl_poke`
// per byte — ~1.7 ns even on its fast path, because the compiler has to
// re-read the control block every time (the store could alias it). An
// encoder that knows how many bytes it is about to produce can instead
// reserve the room once, write straight through a `*u`, and commit the
// length at the end: measured 4096 bytes in 565 ns versus 7061 ns
// through `string_push_char` — 12.5×.
//
//   : *u w ( string_reserve_at out n )     // room for n bytes + NUL
//   … = . w k # u byte …                   // k in [0, n)
//   ( string_commit out n )                // len += n, NUL re-sealed
//
// CONTRACT (for `unsafe` callers — the result is a raw pointer, which
// safe code cannot take) — the returned pointer is valid only until the next
// operation that can grow the buffer. Between `string_reserve_at` and
// `string_commit`, do NOT call any other mutator on `str` (push_char,
// push_str, push_bytes, clear, …) and do NOT write past index n-1: a
// realloc would move the buffer and leave the cursor dangling. Write
// the bytes, commit, then go back to the normal API.
//
// Committing fewer bytes than reserved is fine (encoders whose output
// size is only an upper bound reserve the bound and commit the truth).

@ string_reserve_at String str i n → *u {
    : ( Vec u ) b ( __sbuf str )
    ( vec_reserve [u] b + n 1 )
    // Re-read the control block rather than deriving the result from
    // `b`: `b` is a VIEW of str's ctl (see __sbuf), but strict borrowck
    // cannot know that and would flag a raw pointer escaping an owned
    // local. Going through nurl_peek keeps the provenance on `str`.
    : s ctl . str ctl
    : i len ( nurl_peek ctl 1 )
    : *u p # *u ( nurl_peek ctl 0 )
    ^ # *u + # i p len
}

// requires: the `n` bytes after the String's length were reserved with
// string_reserve_at and written (its `unsafe` caller's half of the pair).
// SAFETY: the caller reserved the `n` bytes and the NUL's behind them
// (string_reserve_at) and has written the n: the new length and the NUL lie
// in that room.
raw @ string_commit String str i n → v {
    ? <= n 0 { ^ } {}
    : s ctl . str ctl
    : i len ( nurl_peek ctl 1 )
    ( nurl_poke ctl 1 + len n )
    : *u p # *u ( nurl_peek ctl 0 )
    : u zero # u 0
    = . p + len n zero
}

// ── Mutators ────────────────────────────────────────────────────────

// A push that finds room - for what it adds and the NUL behind it - is a few
// loads and stores where it is written; one that does not grows the buffer out
// of line.
inline @ string_push_char String str i c → v {
    : s ctl . str ctl
    : i len ( nurl_peek ctl 1 )
    ? >= ( nurl_peek ctl 2 ) + len 2 {
        : *u p # *u ( nurl_peek ctl 0 )
        = . p len # u c
        = . p + len 1 # u 0
        ( nurl_poke ctl 1 + len 1 )
    } { ( __string_push_char_grown str c ) }
}

@ __string_push_char_grown String str i c → v {
    ( vec_push [u] ( __sbuf str ) # u c )
    ( _string_seal str )
}

@ string_push_str String str s raw → v {
    ( string_push_bytes str # *u raw ( nurl_str_len raw ) )
}

// Append exactly `n` raw bytes from `src` onto str's buffer. Unlike
// string_push_str this needs no strlen scan and preserves embedded NUL
// bytes verbatim — the range-append a streaming reader wants when it
// already knows the line length. `src` is borrowed; the bytes are
// copied, str keeps no reference.
inline @ string_push_bytes String str * u src i n → v {
    : s ctl . str ctl
    : i len ( nurl_peek ctl 1 )
    ? & > n 0 > ( nurl_peek ctl 2 ) + len n {
        : *u p # *u ( nurl_peek ctl 0 )
        ( nurl_memcpy # *u + # i p len src n )
        ( nurl_poke ctl 1 + len n )
        = . p + len n # u 0
    } { ( __string_push_bytes_grown str src n ) }
}

@ __string_push_bytes_grown String str * u src i n → v {
    ? > n 0 {
        : ( Vec u ) b ( __sbuf str )
        : i len ( vec_len [u] b )
        ( _vec_reserve_more [u] b + n 1 )
        : *u dst ( vec_data [u] b )
        : *u dst_at # *u + # i dst len
        ( nurl_memcpy dst_at src n )
        : b _ok ( vec_set_len [u] b + len n )
    } {}
    ( _string_seal str )
}

// All of `src` appended onto `str`, exactly — its own length, NULs
// included (string_push_str stops at the first one). `src`'s bytes are
// found after `str` has grown, so nothing read is in a buffer the growth
// freed.
@ string_append String str String src → v {
    : i n ( string_len src )
    ? > n 0 {
        : ( Vec u ) b ( __sbuf str )
        : i len ( vec_len [u] b )
        ( _vec_reserve_more [u] b + n 1 )
        : *u dst ( vec_data [u] b )
        : *u dst_at # *u + # i dst len
        ( nurl_memcpy dst_at # *u ( string_data src ) n )
        : b _ok ( vec_set_len [u] b + len n )
    } {}
    ( _string_seal str )
}

// The `n` bytes of `s` from `off`, appended exactly (NULs included) —
// string_push_bytes over a view, checked once: it panics when the slice
// does not hold them. A tokenizer or a parser appends a token's bytes
// this way without a pointer of its own.
@ string_push_window String str ( Slice u ) s i off i n → v {
    : ( Slice u ) w ( slice_window [u] s off n )
    ( string_push_bytes str ( slice_data [u] w ) n )
}

// Room for `n` more bytes and the NUL, and where they go. (string_reserve_at
// for a small constant: nothing to check, no panic - _vec_reserve_more.)
inline @ __string_room_at String str i n → *u {
    : s ctl . str ctl
    ? <= ( nurl_peek ctl 2 ) + ( nurl_peek ctl 1 ) n { ( _vec_reserve_more [u] ( __sbuf str ) + n 1 ) } {}
    ^ # *u + ( nurl_peek ctl 0 ) ( nurl_peek ctl 1 )
}

// The number's decimal text appended: nurl_str_int's text, written into the
// buffer itself.
@ string_push_int String str i n → v {
    : *u p ( __string_room_at str 20 )
    ( string_commit str ( nurl_put_int # s p n ) )
}

@ string_push_float String str f x → v {
    : *u p ( __string_room_at str 32 )
    ( string_commit str ( nurl_put_float # s p x ) )
}

// Replace str's bytes with exactly `n` bytes from `src` — string_clear
// then string_push_bytes, and on the common path (the buffer already
// holds n + 1 bytes, as a recycled String's does) one copy and two
// stores. `src` may point into str's own buffer.
@ string_set_bytes String str * u src i n → v {
    : s ctl . str ctl
    ? >= ( nurl_peek ctl 2 ) 0 { ( __string_ctl_set ctl src n ) ^ } {}
    // A view: the general path detaches it.
    ( string_clear str )
    ( string_push_bytes str src n )
}

// The owned buffer behind `ctl` (cap ≥ 0) set to src[0..n) and sealed,
// growing it when it cannot hold n + 1. Raw on the control block, so the
// hot callers bind no handle (a binding is a journal registration inside
// a `recover` extent). A `src` inside the buffer is only ever shorter
// than it, so the copy never meets a growth.
@ __string_ctl_set s ctl * u src i n → v {
    : i m ? > n 0 n 0
    ( _vec_ctl_reserve_to [u] ctl + m 1 )
    : *u p # *u ( nurl_peek ctl 0 )
    ( nurl_memmove # s p # s src m )
    ( nurl_poke ctl 1 m )
    = . p m # u 0
}

// string_unstash holding a copy of src[0..n): one copy into a recycled
// buffer when the stash `kind` has one, string_from_bytes when not.
@ string_unstash_bytes i kind * u src i n → String {
    : s ctl ( nurl_stash_pop kind )
    ? == # i ctl 0 { ^ ( string_from_bytes src n ) } {}
    ( __string_ctl_set ctl src n )
    ^ @ String { ctl }
}

@ string_clear String str → v {
    // An owned buffer (cap ≥ 1; a view's is -1) empties in place.
    : s ctl . str ctl
    ? > ( nurl_peek ctl 2 ) 0 {
        ( nurl_poke ctl 1 0 )
        : *u p # *u ( nurl_peek ctl 0 )
        = . p 0 # u 0
        ^
    } {}
    : ( Vec u ) b ( __sbuf str )
    ( vec_clear [u] b )
    ( _string_seal str )
}

// Releases `str` now: the `sink` parameter is dropped on the way out, as
// vec_free's is (docs/MEMORY.md §7.6).
@ string_free sink String str → v {}

// ── Concat ──────────────────────────────────────────────────────────

@ string_concat String a String b → String {
    // (each up to its first NUL, as string_push_str appends)
    : s pa ( string_data a )
    : s pb ( string_data b )
    : i la ( strlen pa )
    : i lb ( strlen pb )
    : ( Vec u ) tmp ( __sbuf_with_room + + la lb 1 )
    : *u dst ( vec_data [u] tmp )
    ( nurl_memcpy dst # *u pa la )
    ( nurl_memcpy # *u + # i dst la # *u pb lb )
    ( nurl_vctl_set . tmp ctl 1 + la lb )
    = . dst + la lb # u 0
    ^ @ String { . tmp ctl }
}

// ── Predicates / search (delegate to nurl_str_* on string_data) ────

@ string_starts_with String str s prefix → b {
    ^ != 0 ( nurl_str_starts ( string_data str ) prefix )
}

// (The String knows its length: the suffix alone is read, however long the
// text before it, and a zero byte in it is a byte like any other.)
@ string_ends_with String str s suffix → b {
    : ( Slice u ) all ( string_bytes str )
    : ( Slice u ) end ( slice_of_str suffix )
    : i m . end len
    ? > m . all len { ^ F } {}
    ^ ( slice_bytes_eq ( slice_window [u] all - . all len m m ) end )
}

@ string_contains String str s needle → b {
    ^ >= ( nurl_str_find ( string_data str ) needle ) 0
}

// Shared strict decimal parser for String and raw-s APIs. Accumulate a
// nonpositive value so INT_MIN never needs an unrepresentable positive
// magnitude. Check before multiplying/subtracting; malformed suffixes still
// report BadFormat even when an earlier prefix exceeded the numeric range.
@ _string_parse_decimal s data i length → !i ParseErr {
    ? == length 0 { ^ @ !i ParseErr { F Empty } } {}
    : *u bytes # *u data
    : i first # i . bytes 0
    : b negative == first 45
    : ~ i index ? | negative == first 43 1 0
    ? == index length { ^ @ !i ParseErr { F Empty } } {}
    // Eighteen digits or fewer cannot leave i64: most numbers are read here,
    // with nothing asked of a digit but that it is one.
    ? <= - length index 18 {
        : ~ i n 0
        ~ < index length {
            : i digit - # i . bytes index 48
            ? >= # u64 digit 10 { ^ @ !i ParseErr { F BadFormat } } {}
            = n + * n 10 digit
            = index + index 1
        }
        ^ @ !i ParseErr { T ? negative - 0 n n }
    } {}
    : i last ? negative 8 7
    : ~ i value 0
    : ~ b overflow F
    ~ < index length {
        : i digit - # i . bytes index 48
        ? | < digit 0 > digit 9 { ^ @ !i ParseErr { F BadFormat } } {}
        ? ! overflow {
            ? | < value -922337203685477580 & == value -922337203685477580 > digit last {
                = overflow T
            } { = value - * value 10 digit }
        } {}
        = index + index 1
    }
    ? overflow { ^ @ !i ParseErr { F Overflow } } {}
    ^ @ !i ParseErr { T ? negative value - 0 value }
}

// Optional sign followed by decimal digits. Empty/sign-only input is Empty,
// malformed bytes are BadFormat, and values outside signed i64 are Overflow.
// Use the String's full byte length: embedded NUL cannot hide a suffix.
@ string_to_int String str → !i ParseErr {
    ^ ( _string_parse_decimal ( string_data str ) ( string_len str ) )
}

// …the same over a view (a query value, a field of a buffer): all of its
// bytes, nothing copied first.
@ slice_to_int ( Slice u ) b → !i ParseErr {
    ^ ( _string_parse_decimal # s ( slice_data [u] b ) ( slice_len [u] b ) )
}

// First byte index at which `needle` occurs in `str`. Empty needle
// matches at 0 (same as nurl_str_find / strstr). Result is None if
// the needle is not present.
@ string_index_of String str s needle → ?i {
    : i n ( nurl_str_find ( string_data str ) needle )
    ? < n 0 { ^ @ ?i { F 0 } } {}
    ^ @ ?i { T n }
}

// Strict decimal float. Either int or fractional part may be empty
// (`.5` and `1.` both accepted) but at least one mantissa digit is
// required overall. Optional exponent must have at least one digit.
@ string_to_float String str → ?f {
    : i len ( string_len str )
    ? == len 0 { ^ @ ?f { F 0.0 } } {}

    : ~ i idx 0
    : i first ( string_get str 0 )
    ? | == first 45 == first 43 { = idx 1 } {}
    ? == idx len { ^ @ ?f { F 0.0 } } {}

    : ~ i int_digits 0
    : ~ b going T
    ~ going {
        ? == idx len { = going F } {
            : i c ( string_get str idx )
            ? == ( is_digit c ) 0 { = going F } {
                = idx + idx 1
                = int_digits + int_digits 1
            }
        }
    }

    : ~ i frac_digits 0
    ? & < idx len == ( string_get str idx ) 46 {
        = idx + idx 1
        = going T
        ~ going {
            ? == idx len { = going F } {
                : i c ( string_get str idx )
                ? == ( is_digit c ) 0 { = going F } {
                    = idx + idx 1
                    = frac_digits + frac_digits 1
                }
            }
        }
    } {}

    ? & == int_digits 0 == frac_digits 0 {
        ^ @ ?f { F 0.0 }
    } {}

    ? < idx len {
        : i c ( string_get str idx )
        ? | == c 101 == c 69 {
            = idx + idx 1
            ? < idx len {
                : i esgn ( string_get str idx )
                ? | == esgn 45 == esgn 43 { = idx + idx 1 } {}
            } {}
            : ~ i exp_digits 0
            = going T
            ~ going {
                ? == idx len { = going F } {
                    : i ec ( string_get str idx )
                    ? == ( is_digit ec ) 0 { = going F } {
                        = idx + idx 1
                        = exp_digits + exp_digits 1
                    }
                }
            }
            ? == exp_digits 0 {
                ^ @ ?f { F 0.0 }
            } {}
        } {}
    } {}

    ? != idx len { ^ @ ?f { F 0.0 } } {}

    : s buf ( string_data str )
    ^ @ ?f { T ( nurl_str_to_float buf ) }
}

// ── Owned-returning transforms ──────────────────────────────────────

@ string_substr String str i from i len → String {
    : i slen ( string_len str )
    : ~ i start from
    ? < start 0 { = start 0 } {}
    ? > start slen { = start slen } {}
    : ~ i n len
    ? < n 0 { = n 0 } {}
    // Against the room left: `start + n` wraps for a length near i64 max.
    ? > n - slen start { = n - slen start } {}
    ? < n 16 { ^ ( __string_short # *u + # i ( string_data str ) start n - ( nurl_vctl_get . str ctl 2 ) start ) } {}

    : ( Vec u ) tmp ( __sbuf_with_room + n 1 )
    : *u dst ( vec_data [u] tmp )
    ? > n 0 {
        : *u src # *u ( string_data str )
        : *u src_at # *u + # i src start
        ( nurl_memcpy dst src_at n )
        ( vec_set_len [u] tmp n )
    } {}
    : u zero # u 0
    = . dst n zero
    ^ @ String { . tmp ctl }
}

// Copy all bytes with ASCII 'A'..'Z' mapped to 'a'..'z'. The output is
// exactly as long as the input, so it is emitted straight through a
// reserved cursor instead of n separate `string_push_char` calls.
@ string_to_lower String str → String {
    : i n ( string_len str )
    : String out ( _string_with_room n )
    ? > n 0 {
        : *u src ( vec_data [u] ( __sbuf str ) )
        : *u w ( string_reserve_at out n )
        : ~ i i 0
        ~ < i n {
            : ~ i c & # i . src i 255
            ? & >= c 65 <= c 90 { = c + c 32 } {}
            = . w i # u c
            = i + i 1
        }
        ( string_commit out n )
    } {}
    ^ out
}

// Copy all bytes with ASCII 'a'..'z' mapped to 'A'..'Z'. Cursor-emitted
// like `string_to_lower`.
@ string_to_upper String str → String {
    : i n ( string_len str )
    : String out ( _string_with_room n )
    ? > n 0 {
        : *u src ( vec_data [u] ( __sbuf str ) )
        : *u w ( string_reserve_at out n )
        : ~ i i 0
        ~ < i n {
            : ~ i c & # i . src i 255
            ? & >= c 97 <= c 122 { = c - c 32 } {}
            = . w i # u c
            = i + i 1
        }
        ( string_commit out n )
    } {}
    ^ out
}

// Bytewise reverse. Safe for ASCII; reverses code units, not UTF-8 scalars.
@ string_reverse String str → String {
    : i n ( string_len str )
    : String out ( _string_with_room n )
    ? > n 0 {
        : *u src ( vec_data [u] ( __sbuf str ) )
        : *u w ( string_reserve_at out n )
        : ~ i i 0
        ~ < i n {
            = . w i . src - - n 1 i
            = i + i 1
        }
        ( string_commit out n )
    } {}
    ^ out
}

// Concatenate `str` with itself `times` times. times ≤ 0 yields empty.
@ string_repeat String str i times → String {
    : i n ( string_len str )
    : i want ? > times 0 ( alloc_size n times ) 0
    : String out ( string_with_cap want )
    : ~ i k 0
    ~ < k times {
        ( string_push_str out ( string_data str ) )
        = k + k 1
    }
    ^ out
}

// Strip leading whitespace bytes (is_space).
@ string_trim_start String str → String {
    : i n ( string_len str )
    : ~ i start 0
    : ~ b more T
    ~ more {
        ? >= start n { = more F } {
            ? == ( is_space ( string_get str start ) ) 0 { = more F } {
                = start + start 1
            }
        }
    }
    ^ ( string_substr str start - n start )
}

// Strip trailing whitespace bytes.
@ string_trim_end String str → String {
    : i n ( string_len str )
    : ~ i end n
    : ~ b more T
    ~ more {
        ? <= end 0 { = more F } {
            ? == ( is_space ( string_get str - end 1 ) ) 0 { = more F } {
                = end - end 1
            }
        }
    }
    ^ ( string_substr str 0 end )
}

// Strip both leading and trailing whitespace.
@ string_trim String str → String {
    : i n ( string_len str )
    : ~ i start 0
    : ~ b more T
    ~ more {
        ? >= start n { = more F } {
            ? == ( is_space ( string_get str start ) ) 0 { = more F } {
                = start + start 1
            }
        }
    }
    : ~ i end n
    = more T
    ~ more {
        ? <= end start { = more F } {
            ? == ( is_space ( string_get str - end 1 ) ) 0 { = more F } {
                = end - end 1
            }
        }
    }
    ^ ( string_substr str start - end start )
}

& `c` @ nurl_simd128_native → i

// Which of the eight bytes at `p` are the byte `each` repeats, a bit for each:
// a zero byte of the difference has no low bits to carry into its high one, and
// the multiplication brings the eight high bits together.
@ __sbuf_marks8 * u p u64 each → i {
    : u64 low 0x7f7f7f7f7f7f7f7f
    : ~ u64 w 0
    : ~ i k 0
    ~ < k 8 { = w | w << & # u64 . p k 255 * k 8 = k + k 1 }
    : u64 x ^^ w each
    : u64 none | | + & x low low x low
    ^ # i & >> * >> ^^ none -1 7 0x0102040810204080 56 255
}

// `str` cut at every byte `c`: the separators are found sixteen bytes at a
// time and kept as the bits of a word for 64 bytes of text. The word's count
// says how many pieces are coming, so the Vec grows once for them, and each
// separator is a bit taken off it, where a search for the next one from each
// piece's start was a call. `lim` is where the text ends for a search (its first
// NUL): what lies past it belongs to the last piece.
@ __string_split_byte String str i c → ( Vec String ) {
    : i n ( string_len str )
    : *u p # *u ( string_data str )
    : i lim ( strnlen # s p n )
    // (What the buffer holds past the text may be read, and is masked off.)
    : i room ( nurl_vctl_get . str ctl 2 )
    // (Where a v128 is no register, wasm without simd128, in two words.)
    : b wide != 0 ( nurl_simd128_native )
    : v128 want ( nurl_v128_bcast8 c )
    : u64 each * 0x0101010101010101 # u64 & c 255
    : ( Vec String ) out ( vec_new [String] )
    : ~ i have 0
    : ~ i start 0
    : ~ i k 0
    ~ T {
        : ~ i m 0
        : ~ i j 0
        ~ & < j 64 < + k j lim {
            : i at + k j
            ? | <= + at 16 lim <= + at 16 room {
                : *u q # *u + # i p at
                : i marks ? wide ( nurl_v128_eqmask8 ( nurl_v128_ld # s q ) want ) | ( __sbuf_marks8 q each ) << ( __sbuf_marks8 # *u + # i q 8 each ) 8
                = m | m << marks j
                = j + j 16
            } {
                ? == & # i . p at 255 c { = m | m << 1 j } {}
                = j + j 1
            }
        }
        ? < - lim k 64 { = m & m - << 1 - lim k 1 } {}
        : i base k
        = k + k 64
        : b last >= k lim
        // (More text: as many again for as much of it, up to a KiB.)
        : i found # i ( nurl_popcnt m )
        : i rest ? last 0 ? < - lim k 1024 - lim k 1024
        ( _vec_reserve_more [String] out + + found >> * found rest 6 ? last 1 2 )
        : *s slots # *s ( vec_data [String] out )
        ~ != m 0 {
            : i at + base # i ( nurl_ctz # u64 m )
            ( __string_piece slots have # *u + # i p start - at start - room start )
            = have + have 1
            = start + at 1
            = m & m - m 1
        }
        ? last { ( __string_piece slots have # *u + # i p start - n start - room start ) } {}
        ( vec_set_len [String] out ? last + have 1 have )
        ? last { ^ out } {}
    }
}

// src[0..n) as a String, for a source that `room` bytes from src on may be
// read of (n or more; less is taken for unknown), at element `at` of a buffer
// that holds nothing there yet.
inline @ __string_piece * s slots i at * u src i n i room → v {
    ? < n 16 {
        : String few ( __string_short src n room )
        = . slots at . few ctl
        ( mem_forget few )
        ^
    } {}
    : ( Vec u ) tmp ( __sbuf_with_room + n 1 )
    : *u dst ( vec_data [u] tmp )
    ( __sbuf_fill dst src n room )
    ( nurl_vctl_set . tmp ctl 1 n )
    = . dst n # u 0
    = . slots at . tmp ctl
    ( mem_forget tmp )
}

// Split `str` on every non-overlapping occurrence of `sep` (raw `s`).
// Always returns at least one element. Empty separator → single-element
// Vec containing a copy of the whole string. Adjacent separators and
// separators at the boundaries produce empty String elements, mirroring
// Rust's `str::split` semantics.
@ string_split String str s sep → ( Vec String ) {
    : i slen ( nurl_str_len sep )
    ? == slen 1 { ^ ( __string_split_byte str & # i . # *u sep 0 255 ) } {}
    : ( Vec String ) out ( vec_new [String] )
    : i n ( string_len str )
    ? == slen 0 {
        ( vec_push [String] out ( string_clone str ) )
        ^ out
    } {}

    : ~ i start 0
    : ~ b going T
    ~ going {
        : s cur # s + # i ( string_data str ) start
        : i found ( nurl_str_find cur sep )
        ? < found 0 {
            ( vec_push [String] out ( string_substr str start - n start ) )
            = going F
        } {
            ( vec_push [String] out ( string_substr str start found ) )
            = start + start + found slen
        }
    }
    ^ out
}

// Replace every non-overlapping occurrence of `from` in `str` with `to`.
// Empty `from` is a no-op (returns a copy of `str`); matching stops at
// byte boundaries, no regex.
@ string_replace String str s from s to → String {
    : i flen ( nurl_str_len from )
    ? == flen 0 { ^ ( string_clone str ) } {}

    : i n ( string_len str )
    : i tlen ( nurl_str_len to )
    : String out ( _string_with_room n )
    : ~ i start 0
    : ~ b going T
    ~ going {
        : s cur # s + # i ( string_data str ) start
        : i found ( nurl_str_find cur from )
        ? < found 0 {
            ( string_push_str out cur )
            = going F
        } {
            ( string_push_bytes out # *u cur found )
            ( string_push_bytes out # *u to tlen )
            = start + start + found flen
        }
    }
    ^ out
}

// Concatenate every element of `parts` into a fresh owned String,
// inserting `sep` between adjacent elements (not before the first or
// after the last). The complement of `string_split`:
// ``string_join ( string_split s `,` ) `,` `` reproduces `s`. `parts` is
// borrowed — its Strings are not consumed.
@ string_join ( Vec String ) parts s sep → String {
    : i n ( vec_len [String] parts )
    : i slen ( nurl_str_len sep )
    // (Room for all of it at once: no buffer outgrown on the way.)
    : ~ i total 0
    : ~ i k 0
    ~ < k n {
        = total + + total ? > k 0 slen 0 ( string_len ( vec_at [String] parts k ) )
        = k + k 1
    }
    : String out ( _string_with_room total )
    = k 0
    ~ < k n {
        ? > k 0 { ( string_push_bytes out # *u sep slen ) } {}
        ( string_push_str out ( string_data ( vec_at [String] parts k ) ) )
        = k + k 1
    }
    ^ out
}

// Count non-overlapping occurrences of `needle` in `str`. Empty needle
// returns 0. After a match the scan resumes past the whole match, so
// ``string_count `aaaa` `aa` `` is 2, not 3.
@ string_count String str s needle → i {
    : i nlen ( nurl_str_len needle )
    ? == nlen 0 { ^ 0 } {}
    : ~ i start 0
    : ~ i count 0
    : ~ b going T
    ~ going {
        : s cur # s + # i ( string_data str ) start
        : i found ( nurl_str_find cur needle )
        ? < found 0 {
            = going F
        } {
            = count + count 1
            = start + start + found nlen
        }
    }
    ^ count
}
