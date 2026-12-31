// model3d/weld.nu — triangles given corner by corner, as triangles that share
// their vertices: corners at the very same place, with the same mark, are one.
//
//   : ~ Weld w ( _weld_new corners )
//   : i v ( _weld_at w bx by bz mark )      // the bits of three 32-bit floats
//   … . w pos

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/vmath/src/noise.nu`

: Weld {
    ( Vec f32 ) pos
    ( Vec i32 ) mark  // one a vertex, while any is not 0
    ( Vec i32 ) slot  // vertex + 1, by hash
    i mask
    b marked
}

@ _weld_new i corners b marked → Weld {
    : ~ i cap 64
    ~ < cap / * 3 corners 4 { = cap * cap 2 }
    ^ @ Weld { ( vec_new [f32] ) ( vec_new [i32] ) ( vec_zeroed [i32] cap ) - cap 1 marked }
}

// (A file may be made so that everything falls into one chain: a chain is
// given up after 64 steps, and the corner becomes a vertex of its own.)
inline @ _weld_at inout Weld w i bx i by i bz i mark → i {
    : ( Slice i32 ) slot ( slice_from_vec [i32] . w slot )
    : ( Slice f32 ) p ( slice_from_vec [f32] . w pos )
    // (-0 and 0 are one place)
    : i kx ? == bx 2147483648 0 bx
    : i ky ? == by 2147483648 0 by
    : i kz ? == bz 2147483648 0 bz
    : ~ i h & ( hash_mix + | kx << ky 32 * 0x2545F4914F6CDD1D | kz << mark 32 ) . w mask
    : ~ i steps 0
    ~ < steps 64 {
        : i at - # i ( slice_at [i32] slot h ) 1
        ? < at 0 { break } {}
        : i ox ( f32_to_bits ( slice_at [f32] p * 3 at ) )
        : i oy ( f32_to_bits ( slice_at [f32] p + * 3 at 1 ) )
        : i oz ( f32_to_bits ( slice_at [f32] p + * 3 at 2 ) )
        ? & & == kx ? == ox 2147483648 0 ox == ky ? == oy 2147483648 0 oy == kz ? == oz 2147483648 0 oz {
            ? ! . w marked { ^ at } {}
            ? == mark # i ( vec_at [i32] . w mark at ) { ^ at } {}
        } {}
        = h & + h 1 . w mask
        = steps + steps 1
    }
    : i n / ( slice_len [f32] p ) 3
    ? < steps 64 { ( slice_put [i32] slot h # i32 + n 1 ) } {}
    ( vec_push [f32] . w pos ( bits_to_f32 bx ) ) ( vec_push [f32] . w pos ( bits_to_f32 by ) ) ( vec_push [f32] . w pos ( bits_to_f32 bz ) )
    ? . w marked { ( vec_push [i32] . w mark # i32 mark ) } {}
    ^ n
}
