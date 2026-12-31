// fluid3d/cache.nu — frames in files, so that a film draws again without simulating again.
//
//   ( volume_save v `smoke_0042.f3d` )                → !v String   (src/state.nu)
//   ( volume_load `smoke_0042.f3d` )                  → !Volume String
//   ( smoke_save s `state.f3d` )   ( smoke_load s `state.f3d` )     to go on from there
//
// and the same for a Part, a Scatter, a Liquid, a Foam and a Drift. What is read back
// is what was written, bit for bit.
//
// A file is a Crate: named lists of 32-bit numbers. Each list is cut into pieces of a
// million numbers, the four bytes of the numbers of a piece laid side by side (all the
// first ones, all the second ones, …), and each piece is a zstd frame.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/par.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/zstd.nu`
$ `kit.nu`

: Crate { ( Vec String ) names ( Vec ( Vec f32 ) ) lists }

: i CRATE_PIECE 1048576

@ crate_new → Crate { ^ @ Crate { ( vec_new [String] ) ( vec_new [( Vec f32 )] ) } }

@ crate_put inout Crate c s name sink ( Vec f32 ) list → v { ( vec_push [String] . c names ( string_from name ) ) ( vec_push [( Vec f32 )] . c lists list ) }

// Whole numbers and f64s, as their bits.
@ crate_put_numbers inout Crate c s name ( Vec f ) list → v {
    : ( Vec f32 ) w ( vec_with_cap [f32] * 2 ( vec_len [f] list ) )
    ~ x list { : i b ( f64_to_bits x ) ( vec_push [f32] w ( bits_to_f32 & b 4294967295 ) ) ( vec_push [f32] w ( bits_to_f32 & >> b 32 4294967295 ) ) }
    ( crate_put c name w )
}

@ __crate_at Crate c s name → i {
    : ~ i k 0
    ~ < k ( vec_len [String] . c names ) { ? != 0 ( nurl_str_eq ( string_data ( vec_at [String] . c names k ) ) name ) { ^ k } {} = k + k 1 }
    ^ -1
}

// The list of that name; empty where there is none.
@ crate_get Crate c s name → ( Vec f32 ) {
    : i k ( __crate_at c name )
    ? < k 0 { ^ ( vec_new [f32] ) } {}
    ^ ( vec_clone [f32] ( vec_at [( Vec f32 )] . c lists k ) )
}

@ crate_numbers Crate c s name → ( Vec f ) {
    : ( Vec f32 ) w ( crate_get c name )
    : ( Vec f ) o ( vec_new [f] )
    : ~ i k 0
    ~ < + k 1 ( vec_len [f32] w ) { ( vec_push [f] o ( bits_to_f64 | ( f32_to_bits ( vec_at [f32] w k ) ) << ( f32_to_bits ( vec_at [f32] w + k 1 ) ) 32 ) ) = k + k 2 }
    ^ o
}

@ __piece ( Vec f32 ) list i from i n → ( Vec u ) {
    : ( Vec u ) raw_ ( vec_zeroed [u] * 4 n )
    : ( Slice u ) to ( slice_from_vec [u] raw_ )
    : ( Slice f32 ) s ( slice_from_vec [f32] list )
    : ~ i k 0
    ~ < k n {
        : i w ( f32_to_bits ( slice_at [f32] s + from k ) )
        ( slice_put [u] to k # u & w 255 ) ( slice_put [u] to + n k # u & >> w 8 255 ) ( slice_put [u] to + * 2 n k # u & >> w 16 255 ) ( slice_put [u] to + * 3 n k # u & >> w 24 255 )
        = k + k 1
    }
    ^ ( zstd_encode_at raw_ 1 )
}

@ __put_word ( Vec u ) o i x → v { : ~ i k 0 ~ < k 8 { ( vec_push [u] o # u & >> x * 8 k 255 ) = k + k 1 } }

@ __io s what s path → String { : ~ String o ( string_from what ) ( string_push_str o ` ` ) ( string_push_str o path ) ^ o }

@ crate_save Crate c s path → !v String {
    : i threads ( sys_cpu_count )
    : ( Vec u ) o ( vec_new [u] )
    ( vec_extend [u] o ( bytes_from_str `FLUID3D1` ) )
    ( __put_word o ( vec_len [String] . c names ) )
    : ~ i k 0
    ~ < k ( vec_len [String] . c names ) {
        : String name ( string_clone ( vec_at [String] . c names k ) )
        : ( Vec f32 ) list ( vec_clone [f32] ( vec_at [( Vec f32 )] . c lists k ) )
        : i n ( vec_len [f32] list )
        : i pieces / + n - CRATE_PIECE 1 CRATE_PIECE
        ( __put_word o ( string_len name ) )
        ( vec_extend [u] o ( bytes_from_str ( string_data name ) ) )
        ( __put_word o n )
        : ( Vec ( Vec u ) ) done ( par_map_index [( Vec u )] pieces threads \ i j → ( Vec u ) { ^ ( __piece list * j CRATE_PIECE ( least_i CRATE_PIECE - n * j CRATE_PIECE ) ) } )
        ~ p done { ( __put_word o ( vec_len [u] p ) ) ( vec_extend [u] o p ) }
        = k + k 1
    }
    ?? ( write_file_bytes path o ) { T _v → { ^ @ !v String { T } } F _e → { ^ @ !v String { F ( __io `cannot write` path ) } } }
}

@ __take_word ( Slice u ) s inout i at → i {
    ? > + at 8 ( slice_len [u] s ) { = at -1 ^ 0 } {}
    : i w ( slice_u64_le s at )
    = at + at 8
    ^ w
}

@ __bad_crate s path → !Crate String { ^ @ !Crate String { F ( __io `not a whole frame file:` path ) } }

@ crate_load s path → !Crate String {
    : ( Vec u ) raw_ ?? ( read_file_bytes path ) { T v → v F _e → { ^ @ !Crate String { F ( __io `cannot read` path ) } } }
    : i total ( vec_len [u] raw_ )
    : ( Slice u ) s ( slice_from_vec [u] raw_ )
    ? < total 16 { ^ ( __bad_crate path ) } {}
    ? ( slice_bytes_eq ( slice_prefix [u] s 8 ) ( slice_of_str `FLUID3D1` ) ) {} { ^ ( __bad_crate path ) }
    : ~ i at 8
    : i lists ( __take_word s at )
    : ~ Crate c ( crate_new )
    : ~ i k 0
    ~ < k lists {
        : i nl ( __take_word s at )
        ? | | < at 0 < nl 0 > nl - total at { ^ ( __bad_crate path ) } {}
        : ( Vec u ) name ( slice_to_vec [u] ( slice_window [u] s at nl ) )
        = at + at nl
        : i n ( __take_word s at )
        : i pieces / + ( least_i n 1099511627776 ) - CRATE_PIECE 1 CRATE_PIECE
        // (each piece has its length in front)
        ? | | < at 0 < n 0 > * 8 pieces - total at { ^ ( __bad_crate path ) } {}
        : ( Vec i ) from ( vec_new [i] )
        : ( Vec i ) len ( vec_new [i] )
        : ~ i j 0
        ~ < j pieces {
            : i m ( __take_word s at )
            ? | | < at 0 < m 0 > m - total at { ^ ( __bad_crate path ) } {}
            ( vec_push [i] from at )
            ( vec_push [i] len m )
            = at + at m
            = j + j 1
        }
        : ( Vec ( Vec f32 ) ) got ( par_map_index [( Vec f32 )] pieces ( sys_cpu_count ) \ i q → ( Vec f32 ) { ^ ( __unpiece raw_ ( vec_at [i] from q ) ( vec_at [i] len q ) ( least_i CRATE_PIECE - n * q CRATE_PIECE ) ) } )
        : ( Vec f32 ) list ( vec_with_cap [f32] n )
        ~ p got { ( vec_extend [f32] list p ) }
        ? != ( vec_len [f32] list ) n { ^ ( __bad_crate path ) } {}
        ( crate_put c ( string_data ( bytes_to_str name ) ) list )
        = k + k 1
    }
    ^ @ !Crate String { T c }
}

// Empty where the piece is not one of n numbers.
@ __unpiece ( Vec u ) file i from i len i n → ( Vec f32 ) {
    : ( Vec u ) part ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] file ) from len ) )
    : ( Vec u ) b ?? ( zstd_decode_limit part * 4 n ) { T v → v F _e → { ^ ( vec_new [f32] ) } }
    ? != ( vec_len [u] b ) * 4 n { ^ ( vec_new [f32] ) } {}
    : ( Slice u ) s ( slice_from_vec [u] b )
    : ( Vec f32 ) o ( vec_with_cap [f32] n )
    : ~ i k 0
    ~ < k n {
        ( vec_push [f32] o ( bits_to_f32 | | | ( slice_byte s k ) << ( slice_byte s + n k ) 8 << ( slice_byte s + * 2 n k ) 16 << ( slice_byte s + * 3 n k ) 24 ) )
        = k + k 1
    }
    ^ o
}
