// The layout rows: `layout ROW N REPS`, one 64-byte record held as an array of
// structs (`aos_*`, a Vec) and as a struct of arrays (`soa_*`, a Soa). Safe
// code: every access is through a bounds-checked slice.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/soa.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/floatbits.nu`

: P { u64 id f x f y f z f vx f vy f vz f mass }

@ step64 u64 x → u64 { ^ + * x 6364136223846793005 1442695040888963407 }

@ fnv u64 h u64 v → u64 { ^ * ^^ h v 1099511628211 }

@ make u64 i → P {
    : u64 h ( step64 i )
    : f v / # f # i >> h 40 16777216.0
    ^ @ P { >> h 20 v * v 2.0 * v 3.0 - v 0.5 - 0.5 v * v 0.25 + 1.0 v }
}

// The columns of `s`: the numbers of the fields are constants.
@ ids ( Soa P ) s → ( Slice u64 ) { ^ ( soa_u64 [P] s ( mem_field [P] id ) ) }

simd @ aos_sum ( Slice P ) ps → u64 {
    : i n ( slice_len [P] ps )
    : ~ u64 s 0
    : ~ i k 0
    ~ < k n { = s + s . ( slice_at [P] ps k ) id = k + k 1 }
    ^ s
}

simd @ soa_sum ( Slice u64 ) id → u64 {
    : i n ( slice_len [u64] id )
    : ~ u64 s 0
    : ~ i k 0
    ~ < k n { = s + s ( slice_at [u64] id k ) = k + k 1 }
    ^ s
}

simd @ aos_step ( Slice P ) ps f dt → v {
    : i n ( slice_len [P] ps )
    : ~ i k 0
    ~ < k n {
        : ~ P p ( slice_at [P] ps k )
        = . p x + . p x * . p vx dt
        = . p y + . p y * . p vy dt
        = . p z + . p z * . p vz dt
        ( slice_put [P] ps k p )
        = k + k 1
    }
}

simd @ axpy ( Slice f ) x ( Slice f ) v f dt → v {
    : i nx ( slice_len [f] x )
    : i nv ( slice_len [f] v )
    : i n ? < nx nv nx nv
    : ~ i k 0
    ~ < k n {
        ( slice_put [f] x k + ( slice_at [f] x k ) * ( slice_at [f] v k ) dt )
        = k + k 1
    }
}

simd @ aos_filter ( Slice P ) ps f lim → u64 {
    : i n ( slice_len [P] ps )
    : ~ u64 c 0
    : ~ i k 0
    ~ < k n {
        : P p ( slice_at [P] ps k )
        ? & > . p mass lim < . p x 0.75 { = c + c 1 } {}
        = k + k 1
    }
    ^ c
}

simd v4 @ soa_filter ( Slice f ) mass ( Slice f ) x f lim → u64 {
    : i nx ( slice_len [f] x )
    : i nm ( slice_len [f] mass )
    : i n ? < nx nm nx nm
    : ~ u64 c 0
    : ~ i k 0
    ~ < k n {
        // (Both are read before either is looked at, as in `aos_filter`.)
        : f m ( slice_at [f] mass k )
        : f at ( slice_at [f] x k )
        ? & > m lim < at 0.75 { = c + c 1 } {}
        = k + k 1
    }
    ^ c
}

@ aos_gather ( Slice P ) ps i n → u64 {
    : ~ u64 r 1
    : ~ u64 h 0
    : ~ i k 0
    ~ < k n {
        = r ( step64 r )
        : P p ( slice_at [P] ps & # i >> r 33 - n 1 )
        : f t + + + + + + . p x . p y . p z . p vx . p vy . p vz . p mass
        = h + h ^^ . p id # u64 ( f64_to_bits t )
        = k + k 1
    }
    ^ h
}

@ soa_gather ( Soa P ) s i n → u64 {
    : ( Slice u64 ) id ( ids s )
    : ( Slice f ) x ( soa_f [P] s ( mem_field [P] x ) )
    : ( Slice f ) y ( soa_f [P] s ( mem_field [P] y ) )
    : ( Slice f ) z ( soa_f [P] s ( mem_field [P] z ) )
    : ( Slice f ) vx ( soa_f [P] s ( mem_field [P] vx ) )
    : ( Slice f ) vy ( soa_f [P] s ( mem_field [P] vy ) )
    : ( Slice f ) vz ( soa_f [P] s ( mem_field [P] vz ) )
    : ( Slice f ) mass ( soa_f [P] s ( mem_field [P] mass ) )
    : ~ u64 r 1
    : ~ u64 h 0
    : ~ i k 0
    ~ < k n {
        = r ( step64 r )
        : i a & # i >> r 33 - n 1
        : f t + + + + + + ( slice_at [f] x a ) ( slice_at [f] y a ) ( slice_at [f] z a ) ( slice_at [f] vx a ) ( slice_at [f] vy a ) ( slice_at [f] vz a ) ( slice_at [f] mass a )
        = h + h ^^ ( slice_at [u64] id a ) # u64 ( f64_to_bits t )
        = k + k 1
    }
    ^ h
}

@ aos_build i n → ( Vec P ) {
    : ( Vec P ) v ( vec_new [P] )
    : ~ i k 0
    ~ < k n { ( vec_push [P] v ( make # u64 k ) ) = k + k 1 }
    ^ v
}

@ soa_build i n → ( Soa P ) {
    : ~ ( SoaMaker P ) m ( soa_maker [P] )
    : ~ i k 0
    ~ < k n { ( soa_add [P] m ( make # u64 k ) ) = k + k 1 }
    ^ ( soa_made [P] m )
}

@ one s row ( Vec P ) a ( Soa P ) s i n i k u64 sum → u64 {
    : f lim + 1.5 * # f k 0.000001
    : u64 ku # u64 k
    ? != 0 ( nurl_str_eq row `aos_sum` ) { ^ ( fnv sum + ( aos_sum ( slice_from_vec [P] a ) ) ku ) } {}
    ? != 0 ( nurl_str_eq row `soa_sum` ) { ^ ( fnv sum + ( soa_sum ( ids s ) ) ku ) } {}
    ? != 0 ( nurl_str_eq row `aos_step` ) { ( aos_step ( slice_from_vec [P] a ) 0.001 ) ^ 0 } {}
    ? != 0 ( nurl_str_eq row `soa_step` ) {
        ( axpy ( soa_f [P] s ( mem_field [P] x ) ) ( soa_f [P] s ( mem_field [P] vx ) ) 0.001 )
        ( axpy ( soa_f [P] s ( mem_field [P] y ) ) ( soa_f [P] s ( mem_field [P] vy ) ) 0.001 )
        ( axpy ( soa_f [P] s ( mem_field [P] z ) ) ( soa_f [P] s ( mem_field [P] vz ) ) 0.001 )
        ^ 0
    } {}
    ? != 0 ( nurl_str_eq row `aos_filter` ) { ^ ( fnv sum ( aos_filter ( slice_from_vec [P] a ) lim ) ) } {}
    ? != 0 ( nurl_str_eq row `soa_filter` ) {
        ^ ( fnv sum ( soa_filter ( soa_f [P] s ( mem_field [P] mass ) ) ( soa_f [P] s ( mem_field [P] x ) ) lim ) )
    } {}
    ? != 0 ( nurl_str_eq row `aos_gather` ) { ^ ( fnv sum + ( aos_gather ( slice_from_vec [P] a ) n ) ku ) } {}
    ? != 0 ( nurl_str_eq row `soa_gather` ) { ^ ( fnv sum + ( soa_gather s n ) ku ) } {}
    ? != 0 ( nurl_str_eq row `aos_push` ) { ^ ( fnv sum + . ( vec_at [P] ( aos_build n ) - n 1 ) id ku ) } {}
    : ( Soa P ) built ( soa_build n )
    ^ ( fnv sum + ( slice_at [u64] ( ids built ) - n 1 ) ku )
}

@ main → i {
    ? != ( nurl_argv_count ) 4 { ^ 2 } {}
    : s row ( nurl_argv_get 1 )
    : i n ( nurl_str_to_int ( nurl_argv_get 2 ) )
    : i reps ( nurl_str_to_int ( nurl_argv_get 3 ) )
    : ( Vec P ) a ( aos_build n )
    : ( Soa P ) s ( soa_build n )
    : i inner ? > / 1048576 n 1 / 1048576 n 1
    : ~ i best 0
    : ~ u64 sum 0
    : ~ i r 0
    ~ < r reps {
        : i t0 ( monotonic_ns )
        : ~ i k 0
        ~ < k inner { = sum ( one row a s n k sum ) = k + k 1 }
        : i dt - ( monotonic_ns ) t0
        ? | == r 0 < dt best { = best dt } {}
        = r + r 1
    }
    ? != 0 ( nurl_str_eq row `aos_step` ) { = sum ( aos_gather ( slice_from_vec [P] a ) n ) } {}
    ? != 0 ( nurl_str_eq row `soa_step` ) { = sum ( soa_gather s n ) } {}
    ( nurl_print_int # i & sum 0x7fffffffffffffff )
    ( nurl_print ` ` )
    ( nurl_print_int best )
    ( nurl_println ` 0` )
    ^ 0
}
