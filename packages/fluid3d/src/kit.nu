// fluid3d/kit.nu — what the simulations share on the device: launching a checked
// kernel, sums, running sums, sorting.
//
// A 32-bit word lies in an f32 buffer as its bits. All of these give the same bits
// whatever the number of threads: every sum is taken in a fixed order.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/gpukit/src/checked.nu`

// (No room at all, which every launch refuses, for a number that cannot be.)
@ fl_f32 GpuKit kit i n → GkBuf { ^ ( gk_dbuf_new kit ? | < n 0 > n 1099511627776 0 ? < n 4 4 * 4 / + n 3 4 GK_F32 ) }

// x as a whole number from lo to hi; `other` where it is none.
@ fl_whole f x i lo i hi i other → i { ^ ? <= x # f lo lo ? >= x # f hi hi ? < x # f hi # i x other }

@ fl_finite f x → b { ^ < ( float_abs x ) 1.0e300 }

// The cells along an axis, a multiple of `step`; 0 where there can be none.
@ fl_side f size f cell i step → i {
    : f x / size cell
    ? & & > cell 0.0 >= size 0.0 & <= x 1.0e6 ( fl_finite cell ) {} { ^ 0 }
    : i n # i ( float_ceil - x 1.0e-6 )
    ^ * step ? < n step 1 / + n - step 1 step
}

// Whether a kernel can count that many cells, and the places of their faces.
@ fl_fits i nx i ny i nz → b {
    ^ & & & > nx 0 > ny 0 > nz 0 & & <= nx 2000000 & <= ny 2000000 <= nz 2000000 < * * + # f nx 1.0 + # f ny 1.0 + # f nz 1.0 2147483000.0
}

// How long the next step is of `left` seconds in even steps of at most `most`; 0
// where that would take for ever.
@ fl_part f left f most → f {
    : f parts ( float_ceil - / left most 1.0e-9 )
    ? <= parts 1.0e6 {} { ^ 0.0 }
    ^ ? <= parts 1.0 left / left parts
}

// Runs the body `mk` makes over n threads. One name is one body.
@ fl_go GpuKit kit inout GkCall c s name ( @ String ) mk i n → b {
    ? <= n 0 { ^ T } {}
    : b good ( gk_run_checked_dev_tagged kit c name name mk / + n 255 256 256 )
    ? & ! good != 0 ( nurl_str_len ( gk_checked_error c ) ) { ( nurl_eprint name ) ( nurl_eprint `: ` ) ( nurl_eprintln ( gk_checked_error c ) ) } {}
    ^ good
}

@ least_i i a i b → i { ^ ? < a b a b }

@ most_i i a i b → i { ^ ? > a b a b }

@ fl_text s a → String { ^ ( string_from a ) }

@ fl_join s a s b → String { : ~ String o ( string_from a ) ( string_push_str o b ) ^ o }

@ fl_join3 s a s b s c → String { : ~ String o ( fl_join a b ) ( string_push_str o c ) ^ o }

// The first n numbers of a.
@ fl_fill GpuKit kit GkBuf a i n f x → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `a` a ) ( gk_call_i64 c `n` n ) ( gk_call_f64 c `x` x )
    ^ ( fl_go kit c `fl_fill` \ → String { ^ ( fl_text `if (gid < n) { ST(a, gid, (float)x); }` ) } n )
}

@ fl_upload GpuKit kit GkBuf b ( Vec f32 ) v → b {
    ? == 0 ( vec_len [f32] v ) { ^ T } {}
    ^ ( gk_dbuf_upload_bytes kit ( gk_buf_view b 0 ( vec_len [f32] v ) ) ( gpu_bytes_f32 ( slice_from_vec [f32] v ) ) )
}

// The first n numbers of b on the host; empty on a device error.
@ fl_download GpuKit kit GkBuf b i n → ( Vec f32 ) {
    : ( Vec f32 ) v ( vec_zeroed [f32] n )
    ? == n 0 { ^ v } {}
    ? ( gk_dbuf_download_bytes kit ( gk_buf_view b 0 n ) ( gpu_bytes_f32 ( slice_from_vec [f32] v ) ) ) {} { ^ ( vec_new [f32] ) }
    ^ v
}

@ fl_copy GpuKit kit GkBuf dst GkBuf src i n → b { ^ ( gk_dbuf_copy kit ( gk_buf_view dst 0 n ) ( gk_buf_view src 0 n ) ) }

// A buffer on the device by itself, its values as they are now.
@ fl_twin GpuKit kit GkBuf src → GkBuf {
    : GkBuf b ( gk_dbuf_new kit ( gk_buf_len src ) GK_F32 )
    : b _c ( gk_dbuf_copy kit b src )
    ^ b
}

// ── one number out of many ──

// Room for the partial results over up to n numbers, and for `few` finished ones.
: Reduce { GkBuf a GkBuf b GkBuf out }

@ reduce_new GpuKit kit i n i few → Reduce {
    ^ @ Reduce { ( gk_dbuf_new kit + 1 / + n 255 256 GK_F64 ) ( gk_dbuf_new kit + 1 / + n 65535 65536 GK_F64 ) ( gk_dbuf_new kit few GK_F64 ) }
}

// (op 0 adds, 1 keeps the greatest)
@ __reduce_rest GpuKit kit Reduce r i n i op i slot → b {
    : i m / + n 255 256
    : i m2 / + m 255 256
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `a` . r a ) ( gk_call_dev c `o` . r b ) ( gk_call_i64 c `n` m ) ( gk_call_i64 c `op` op )
    : ~ b ok ( fl_go kit c `fl_reduce2` \ → String { ^ ( fl_text `
long long k0 = gid * 256; if (k0 >= n) { return; } double s = 0.0;
for (int k = 0; k < 256; k++) { if (k0 + k < n) { double v = LD(a, k0 + k); s = op == 0 ? s + v : (v > s ? v : s); } }
ST(o, gid, s);
` ) } m2 )
    : ~ GkCall d ( gk_call_new )
    ( gk_call_dev_in d `a` . r b ) ( gk_call_dev d `o` . r out ) ( gk_call_i64 d `n` m2 ) ( gk_call_i64 d `op` op ) ( gk_call_i64 d `slot` slot )
    = ok & ok ( fl_go kit d `fl_reduce3` \ → String { ^ ( fl_text `
if (gid > 0) { return; } double s = 0.0;
for (long long k = 0; k < n; k++) { double v = LD(a, k); s = op == 0 ? s + v : (v > s ? v : s); }
ST(o, slot, s);
` ) } 1 )
    ^ ok
}

// out[slot] = Σ x·y
@ fl_dot GpuKit kit Reduce r GkBuf x GkBuf y i n i slot → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev_in c `y` y ) ( gk_call_dev c `o` . r a ) ( gk_call_i64 c `n` n )
    ^ & ( fl_go kit c `fl_dot` \ → String { ^ ( fl_text `
long long k0 = gid * 256; if (k0 >= n) { return; } double s = 0.0; int m = n - k0 < 256 ? (int)(n - k0) : 256;
for (int k = 0; k < m; k++) { s += (double)(LD(x, k0 + k) * LD(y, k0 + k)); }
ST(o, gid, s);
` ) } / + n 255 256 ) ( __reduce_rest kit r n 0 slot )
}

// out[slot] = max |x|, over every numbers `from`, `from + step`, …
@ fl_most GpuKit kit Reduce r GkBuf x i n i slot → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `o` . r a ) ( gk_call_i64 c `n` n )
    ^ & ( fl_go kit c `fl_most` \ → String { ^ ( fl_text `
long long k0 = gid * 256; if (k0 >= n) { return; } float s = 0.0f; int m = n - k0 < 256 ? (int)(n - k0) : 256;
for (int k = 0; k < m; k++) { float v = fabsf(LD(x, k0 + k)); s = v > s ? v : s; }
ST(o, gid, (double)s);
` ) } / + n 255 256 ) ( __reduce_rest kit r n 1 slot )
}

// out[slot] = Σ of every `step`-th number of x, beginning with number `at`.
@ fl_sum GpuKit kit Reduce r GkBuf x i n i step i at i slot → b {
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `x` x ) ( gk_call_dev c `o` . r a ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `step` step ) ( gk_call_i64 c `at` at )
    ^ & ( fl_go kit c `fl_sum` \ → String { ^ ( fl_text `
long long k0 = gid * 256; if (k0 >= n) { return; } double s = 0.0; int m = n - k0 < 256 ? (int)(n - k0) : 256;
for (int k = 0; k < m; k++) { s += (double)LD(x, (k0 + k) * step + at); }
ST(o, gid, s);
` ) } / + n 255 256 ) ( __reduce_rest kit r n 0 slot )
}

// The finished numbers.
@ fl_results GpuKit kit Reduce r → ( Vec f ) {
    : ( Vec f ) v ( vec_zeroed [f] ( gk_buf_len . r out ) )
    : b _d ( gk_dbuf_download kit . r out v )
    ^ v
}

// ── running sums ──

// How much there was before each: x[k] becomes x[0] + … + x[k-1], whole numbers as
// bits. `tmp` holds n / 63 + 8 numbers. The whole sum goes to tmp[0].
@ fl_scan GpuKit kit GkBuf x GkBuf tmp i n → b {
    // where each level's sums begin in tmp, 64 numbers into one
    : ( Vec i ) at ( vec_new [i] )
    : ( Vec i ) len ( vec_new [i] )
    : ~ i m n
    : ~ i p 4
    ~ > m 1 {
        = m / + m 63 64
        ( vec_push [i] at p )
        ( vec_push [i] len m )
        = p + p * 4 / + m 3 4
    }
    ? == 0 ( vec_len [i] at ) { ( vec_push [i] at p ) ( vec_push [i] len 1 ) } {}
    : ~ b ok T
    : i levels ( vec_len [i] at )
    : ~ i l 0
    ~ < l levels {
        : i on ( vec_at [i] len l )
        : i in ? == l 0 n ( vec_at [i] len - l 1 )
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev c `x` x ) ( gk_call_dev c `t` tmp ) ( gk_call_i64 c `n` in ) ( gk_call_i64 c `at` ? == l 0 -1 ( vec_at [i] at - l 1 ) ) ( gk_call_i64 c `to` ( vec_at [i] at l ) )
        = ok & ok ( fl_go kit c `fl_scan_up` \ → String { ^ ( fl_text `
long long k0 = gid * 64; if (k0 >= n) { return; } unsigned int s = 0u; int m = n - k0 < 64 ? (int)(n - k0) : 64;
if (at < 0) { for (int k = 0; k < m; k++) { s += AS_UINT(LD(x, k0 + k)); } } else { for (int k = 0; k < m; k++) { s += AS_UINT(LD(t, at + k0 + k)); } }
ST(t, to + gid, AS_FLOAT(s)); if (n <= 64) { ST(t, 0, AS_FLOAT(s)); }
` ) } on )
        = l + l 1
    }
    = l - levels 1
    ~ >= l 0 {
        : i on ( vec_at [i] len l )
        : i in ? == l 0 n ( vec_at [i] len - l 1 )
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev c `x` x ) ( gk_call_dev c `t` tmp ) ( gk_call_i64 c `n` in ) ( gk_call_i64 c `at` ? == l 0 -1 ( vec_at [i] at - l 1 ) ) ( gk_call_i64 c `to` ( vec_at [i] at l ) )
        ( gk_call_i64 c `top` ? == l - levels 1 1 0 )
        = ok & ok ( fl_go kit c `fl_scan_down` \ → String { ^ ( fl_text `
long long k0 = gid * 64; if (k0 >= n) { return; } unsigned int s = top > 0 ? 0u : AS_UINT(LD(t, to + gid)); int m = n - k0 < 64 ? (int)(n - k0) : 64;
if (at < 0) { for (int k = 0; k < m; k++) { unsigned int v = AS_UINT(LD(x, k0 + k)); ST(x, k0 + k, AS_FLOAT(s)); s += v; } }
else { for (int k = 0; k < m; k++) { unsigned int v = AS_UINT(LD(t, at + k0 + k)); ST(t, at + k0 + k, AS_FLOAT(s)); s += v; } }
` ) } on )
        = l - l 1
    }
    ^ ok
}

// The word at the front of a buffer.
@ fl_word GpuKit kit GkBuf b → i {
    : ( Vec f32 ) v ( fl_download kit b 1 )
    ^ ?? ( vec_get [f32] v 0 ) { T x → ( f32_to_bits x ) F → 0 }
}

// ── sorting ──

: Sorter { GkBuf key2 GkBuf val2 GkBuf hist GkBuf tmp }

@ sorter_new GpuKit kit i n → Sorter {
    : i h * 16 + 1 / + n 63 64
    ^ @ Sorter { ( fl_f32 kit n ) ( fl_f32 kit n ) ( fl_f32 kit h ) ( fl_f32 kit + 16 / h 48 ) }
}

// Sorts the n keys below 2^bits, and the words of `val` with them; equal keys keep
// their order. Four bits a pass: each run of 64 keys counts its digits, the counts
// are summed up, and the runs hand their keys on in order.
@ fl_sort GpuKit kit Sorter s GkBuf key GkBuf val i n i bits → b {
    : i runs / + n 63 64
    : ~ b ok T
    : ~ i shift 0
    : ~ b here T
    ~ < shift bits {
        : ~ GkCall c ( gk_call_new )
        ( gk_call_dev_in c `key` ? here key . s key2 ) ( gk_call_dev c `hist` . s hist ) ( gk_call_i64 c `n` n ) ( gk_call_i64 c `runs` runs ) ( gk_call_i64 c `shift` shift )
        = ok & ok ( fl_go kit c `fl_sort_count` \ → String { ^ ( fl_text `
long long k0 = gid * 64; if (k0 >= n) { return; } int m = n - k0 < 64 ? (int)(n - k0) : 64; unsigned long long lo = 0; unsigned long long hi = 0; int sh = (int)shift;
for (int k = 0; k < m; k++) { unsigned int d = (AS_UINT(LD(key, k0 + k)) >> sh) & 15u; if (d < 8u) { lo += 1ull << (d * 8u); } else { hi += 1ull << ((d - 8u) * 8u); } }
for (int d = 0; d < 8; d++) { ST(hist, (long long)d * runs + gid, AS_FLOAT((unsigned int)((lo >> (8 * d)) & 255ull))); ST(hist, (long long)(d + 8) * runs + gid, AS_FLOAT((unsigned int)((hi >> (8 * d)) & 255ull))); }
` ) } runs )
        = ok & ok ( fl_scan kit . s hist . s tmp * 16 runs )
        : ~ GkCall d ( gk_call_new )
        ( gk_call_dev_in d `key` ? here key . s key2 ) ( gk_call_dev_in d `val` ? here val . s val2 ) ( gk_call_dev d `ko` ? here . s key2 key ) ( gk_call_dev d `vo` ? here . s val2 val )
        ( gk_call_dev_in d `hist` . s hist ) ( gk_call_i64 d `n` n ) ( gk_call_i64 d `runs` runs ) ( gk_call_i64 d `shift` shift )
        = ok & ok ( fl_go kit d `fl_sort_move` \ → String { ^ ( fl_text `
long long k0 = gid * 64; if (k0 >= n) { return; } int m = n - k0 < 64 ? (int)(n - k0) : 64; unsigned long long lo = 0; unsigned long long hi = 0; int sh = (int)shift;
for (int k = 0; k < m; k++) {
    float w = LD(key, k0 + k); unsigned int d = (AS_UINT(w) >> sh) & 15u; unsigned int before;
    if (d < 8u) { before = (unsigned int)((lo >> (d * 8u)) & 255ull); lo += 1ull << (d * 8u); } else { before = (unsigned int)((hi >> ((d - 8u) * 8u)) & 255ull); hi += 1ull << ((d - 8u) * 8u); }
    long long to = (long long)AS_UINT(LD(hist, (long long)d * runs + gid)) + (long long)before; ST(ko, to, w); ST(vo, to, LD(val, k0 + k));
}
` ) } runs )
        = here ! here
        = shift + shift 4
    }
    ? here {} { = ok & & ok ( fl_copy kit key . s key2 n ) ( fl_copy kit val . s val2 n ) }
    ^ ok
}
