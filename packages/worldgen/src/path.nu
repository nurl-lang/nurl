// worldgen/path.nu — the way of a camera: smooth, over ground and water, never into them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `world.nu`

// Places two metres apart along a curve through `marks` (their heights do not count),
// `above` metres over the highest ground or water within `calm` metres of the way, so
// that the camera rises before a hill and does not bob over every stone.
@ world_path World w ( Vec V3 ) marks f above f calm → ( Vec V3 ) {
    : ( Vec V3 ) line ( vec_new [V3] )
    : i m ( vec_len [V3] marks )
    ? == m 0 { ^ line } {}
    ( vec_push [V3] line ( vec_at [V3] marks 0 ) )
    : ~ i k 0
    ~ < k - m 1 {
        : V3 a ( vec_at [V3] marks ? > k 0 - k 1 0 )
        : V3 b ( vec_at [V3] marks k )
        : V3 c ( vec_at [V3] marks + k 1 )
        : V3 d ( vec_at [V3] marks ? < + k 2 m + k 2 - m 1 )
        : i n + 1 # i / ( v3_dist b c ) 0.5
        : ~ i j 1
        ~ <= j n {
            : f t / # f j # f n
            : V3 q @ V3 { ( hermite . b x * 0.5 - . c x . a x . c x * 0.5 - . d x . b x t ) 0.0 ( hermite . b z * 0.5 - . c z . a z . c z * 0.5 - . d z . b z t ) }
            : V3 last ( vec_at [V3] line - ( vec_len [V3] line ) 1 )
            ? | >= ( float_hypot - . q x . last x - . q z . last z ) 2.0 & == k - m 2 == j n { ( vec_push [V3] line q ) } {}
            = j + j 1
        }
        = k + k 1
    }
    : i n ( vec_len [V3] line )
    : i r # i ( f_max 1.0 * 0.25 calm )
    // the highest within twice the reach, then its mean twice over the reach: never lower
    : ( Vec f ) high ( vec_new [f] )
    ~ q line { ( vec_push [f] high ( world_surface w . q x . q z ) ) }
    : ( Vec f ) top ( vec_new [f] )
    = k 0
    ~ < k n {
        : ~ f h -1.0e30
        : ~ i j - k * 2 r
        ~ <= j + k * 2 r { ? & >= j 0 < j n { = h ( f_max h ( vec_at [f] high j ) ) } {} = j + j 1 }
        ( vec_push [f] top h )
        = k + k 1
    }
    : ( Vec f ) smooth ( __mean ( __mean top r ) r )
    : ( Vec V3 ) out ( vec_new [V3] )
    = k 0
    ~ < k n { : V3 q ( vec_at [V3] line k ) ( vec_push [V3] out @ V3 { . q x + above ( vec_at [f] smooth k ) . q z } ) = k + k 1 }
    ^ out
}

@ __mean ( Vec f ) v i r → ( Vec f ) {
    : i n ( vec_len [f] v )
    : ( Vec f ) out ( vec_new [f] )
    : ~ i k 0
    ~ < k n {
        : ~ f s 0.0
        : ~ i j - k r
        ~ <= j + k r { = s + s ( vec_at [f] v ? < j 0 0 ? >= j n - n 1 j ) = j + j 1 }
        ( vec_push [f] out / s # f + 1 * 2 r )
        = k + k 1
    }
    ^ out
}

// The place `t` of the way (0 … 1) along a path of even steps.
@ path_at ( Vec V3 ) path f t → V3 {
    : i n ( vec_len [V3] path )
    ? == n 0 { ^ ( v3_zero ) } {}
    : f u * ( f_clamp t 0.0 1.0 ) # f - n 1
    : i k # i ( f_min u # f ? > n 1 - n 2 0 )
    ? < n 2 { ^ ( vec_at [V3] path 0 ) } {}
    ^ ( v3_lerp ( vec_at [V3] path k ) ( vec_at [V3] path + k 1 ) - u # f k )
}

// Up the nearest river to `from` that has `long` metres above it (or, where none has, the
// nearest to its spring): marks for world_path.
@ world_river_marks World w V3 from f long → ( Vec V3 ) {
    : ( Vec V3 ) out ( vec_new [V3] )
    : Lines l . w rivers
    : f cell ( plan_cell . w plan )
    : f half * 0.5 . . w plan size
    : ~ i best -1
    : ~ f bd 1.0e18
    : ~ i k 0
    ~ < k ( lines_len l ) {
        : f d ( float_hypot - - * cell ( line_get l k 0 ) half . from x - - * cell ( line_get l k 2 ) half . from z )
        // (one that goes on upwards for long enough before any that does not)
        : i up - k # i / long cell
        : b goes ? < up 0 F == ( vec_at [i] . l line up ) ( vec_at [i] . l line k )
        : f cost ? goes d + d 1.0e6
        ? < cost bd { = bd cost = best k } {}
        = k + k 1
    }
    ? < best 0 { ^ out } {}
    : i id ( vec_at [i] . l line best )
    : i step ( _at_least 1 # i / 18.0 cell )
    : ~ f gone 0.0
    ~ & & >= best 0 == ( vec_at [i] . l line best ) id < gone long {
        ( vec_push [V3] out ( v3 - * cell ( line_get l best 0 ) half ( line_get l best 1 ) - * cell ( line_get l best 2 ) half ) )
        = best - best step
        = gone + gone 18.0
    }
    ^ out
}

@ _at_least i a i b → i { ^ ? > a b a b }
