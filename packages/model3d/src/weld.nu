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
    // bounded: a slot or two for each corner there will be, which its caller has counted in the file
    ^ @ Weld { ( vec_new [f32] ) ( vec_new [i32] ) ( vec_zeroed [i32] cap ) - cap 1 marked }
}

// Where a slot is looked for first.
inline @ __slot_of i kx i ky i kz i mark i mask → i { ^ & ( hash_mix + | kx << ky 32 * 0x2545F4914F6CDD1D | kz << mark 32 ) mask }

// Room for three corners more, where nobody knows how many there will be.
@ _weld_room inout Weld w → v {
    : i n / ( vec_len [f32] . w pos ) 3
    ? < * 4 + n 3 * 3 + . w mask 1 { ^ } {}
    : i cap * 2 + . w mask 1
    // bounded: two or three slots for each vertex that was read
    : ( Vec i32 ) slots ( vec_zeroed [i32] cap )
    = . w mask - cap 1
    : ~ i v 0
    ~ < v n {
        : i x ( f32_to_bits ( vec_at [f32] . w pos * 3 v ) )
        : i y ( f32_to_bits ( vec_at [f32] . w pos + * 3 v 1 ) )
        : i z ( f32_to_bits ( vec_at [f32] . w pos + * 3 v 2 ) )
        : ~ i h ( __slot_of ? == x 2147483648 0 x ? == y 2147483648 0 y ? == z 2147483648 0 z ? . w marked # i ( vec_at [i32] . w mark v ) 0 . w mask )
        : ~ i steps 0
        ~ & < steps 64 != 0 # i ( vec_at [i32] slots h ) { = h & + h 1 . w mask = steps + steps 1 }
        ? < steps 64 { ( vec_put [i32] slots h # i32 + v 1 ) } {}
        = v + v 1
    }
    = . w slot slots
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
    : ~ i h ( __slot_of kx ky kz mark . w mask )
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
