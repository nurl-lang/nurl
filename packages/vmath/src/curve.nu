// vmath/curve.nu — ways from one value to the next: easing, splines, and a
// `Track`, a value over time from keys.
//
//   : ~ Track3 t ( track3_new )
//   ( track3_key t 0.0 ( v3 0.0 2.0 9.0 ) )
//   ( track3_key t 4.0 ( v3 6.0 3.0 2.0 ) )
//   ( track3_at t 1.5 )            smooth through every key, still at both ends

$ `stdlib/core/vec.nu`
$ `vec.nu`

// Slow at both ends: 0 … 1 for t in 0 … 1.
@ ease_in_out f t → f { : f x ( f_clamp t 0.0 1.0 ) ^ * * * x x x + * x - * x 6.0 15.0 10.0 }

@ ease_out f t → f { : f x - 1.0 ( f_clamp t 0.0 1.0 ) ^ - 1.0 * * x x x }

@ ease_in f t → f { : f x ( f_clamp t 0.0 1.0 ) ^ * * x x x }

// From p to q in t = 0 … 1, with the velocities m and n at the ends.
@ hermite f p f m f q f n f t → f {
    : f t2 * t t
    : f t3 * t2 t
    ^ + + + * p + - * 2.0 t3 * 3.0 t2 1.0 * m + - t3 * 2.0 t2 t * q - * 3.0 t2 * 2.0 t3 * n - t3 t2
}

: Track3 { ( Vec f ) t ( Vec V3 ) v }

@ track3_new → Track3 { ^ @ Track3 { ( vec_new [f] ) ( vec_new [V3] ) } }

// Keys may come in any order; a second key at one time replaces the first.
@ track3_key inout Track3 k f t V3 v → v {
    : ~ i at ( vec_len [f] . k t )
    ~ & > at 0 > ( vec_at [f] . k t - at 1 ) t { = at - at 1 }
    ? & > at 0 == ( vec_at [f] . k t - at 1 ) t { ( vec_put [V3] . k v - at 1 v ) ^ } {}
    : b _a ( vec_insert [f] . k t at t )
    : b _b ( vec_insert [V3] . k v at v )
}

// The last key at or before t (0 when there is none).
@ keys_find ( Vec f ) ts f t → i {
    : ~ i lo 0
    : ~ i hi ( vec_len [f] ts )
    ~ > - hi lo 1 {
        : i m / + lo hi 2
        ? <= ( vec_at [f] ts m ) t { = lo m } { = hi m }
    }
    ^ lo
}

// The velocity through key i, by its neighbours; none at the ends.
@ __track3_vel Track3 k i i → V3 {
    ? | == i 0 == i - ( vec_len [f] . k t ) 1 { ^ ( v3_zero ) } {}
    : f d - ( vec_at [f] . k t + i 1 ) ( vec_at [f] . k t - i 1 )
    ^ ( v3_scale ( v3_sub ( vec_at [V3] . k v + i 1 ) ( vec_at [V3] . k v - i 1 ) ) / 1.0 d )
}

@ track3_at Track3 k f t → V3 {
    : i n ( vec_len [f] . k t )
    ? == n 0 { ^ ( v3_zero ) } {}
    ? <= t ( vec_at [f] . k t 0 ) { ^ ( vec_at [V3] . k v 0 ) } {}
    ? >= t ( vec_at [f] . k t - n 1 ) { ^ ( vec_at [V3] . k v - n 1 ) } {}
    : i i0 ( keys_find . k t t )
    : f t0 ( vec_at [f] . k t i0 )
    : f d - ( vec_at [f] . k t + i0 1 ) t0
    : f x / - t t0 d
    : V3 a ( vec_at [V3] . k v i0 )
    : V3 b ( vec_at [V3] . k v + i0 1 )
    : V3 m ( v3_scale ( __track3_vel k i0 ) d )
    : V3 q ( v3_scale ( __track3_vel k + i0 1 ) d )
    ^ @ V3 { ( hermite . a x . m x . b x . q x x ) ( hermite . a y . m y . b y . q y x ) ( hermite . a z . m z . b z . q z x ) }
}

// A number over time: the same, one component.
: Track1 { Track3 t }

@ track1_new → Track1 { ^ @ Track1 { ( track3_new ) } }

@ track1_key inout Track1 k f t f x → v { ( track3_key . k t t @ V3 { x 0.0 0.0 } ) }

@ track1_at Track1 k f t → f { ^ . ( track3_at . k t t ) x }
