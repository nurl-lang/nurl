// world3d/fly_wire.nu — a packed world made small for the way through a network.
//
// Each list is laid out so that what is alike stands together, and deflated; the page
// lays it back where it was. Some numbers lose what nobody sees: places in a tree's or a
// stone's mesh keep 12 bits, its normals 5, how much of each layer covers the ground 6,
// and trees stand where they did to 6 cm. The water has no height where it is dry, the
// skins go as JPEG. Trees come sorted, without their turn and lightness: the page shuffles
// them square by square and gives them those.
//
// The JSON has two things more: `whole`, the length of the lists when they are laid back,
// and `wire`, the bytes of each on the way, in the order of `FlyPack`.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/ext/compress.nu`
$ `deps/image/src/image.nu`
$ `fly.nu`

// The records of `s`, each `wide` bytes, as all first bytes, then all second ones, ….
// `keep`: of each byte of a record the bits that stay.
@ __planes ( Slice u ) s i wide ( Vec i ) keep → ( Vec u ) {
    : i n / ( slice_len [u] s ) wide
    : ( Vec u ) out ( vec_with_cap [u] * n wide )
    : ~ i c 0
    ~ < c wide {
        : i mask ? < c ( vec_len [i] keep ) ( vec_at [i] keep c ) 255
        : ~ i k c
        ~ < k * n wide { ( vec_push [u] out # u & mask # i ( slice_at [u] s k ) ) = k + k wide }
        = c + c 1
    }
    ^ out
}

// A grid of n × n numbers of two bytes as what each is off from what its neighbours to the
// left and above say; first the low bytes, then the high ones.
@ __slopes ( Slice u ) s i n → ( Vec u ) {
    : ( Vec u ) out ( vec_zeroed [u] * 2 * n n )
    : ( Slice u ) o ( slice_from_vec [u] out )
    : ( Vec i ) above ( vec_zeroed [i] + n 1 )
    : ( Slice i ) up ( slice_from_vec [i] above )
    : ~ i k 0
    : ~ i y 0
    ~ < y n {
        : ~ i left 0  // the number to the left, and the one above that
        : ~ i corner 0
        : ~ i x 0
        ~ < x n {
            : i v + # i ( slice_at [u] s * 2 k ) << # i ( slice_at [u] s + * 2 k 1 ) 8
            : i over ( slice_at [i] up x )
            : i d - v - + left over corner
            // (in sixteen bits; small ones of both signs have small numbers)
            : i w ? > & d 65535 32767 - & d 65535 65536 & d 65535
            : i z & ? < w 0 - * -2 w 1 * 2 w 65535
            ( slice_put [u] o k # u & z 255 )
            ( slice_put [u] o + * n n k # u >> z 8 )
            = corner over
            = left v
            ( slice_put [i] up x v )
            = k + k 1
            = x + x 1
        }
        = y + y 1
    }
    ^ out
}

// The water's heights, 0 where it lies under the ground for some steps around.
@ __wet ( Slice u ) land ( Slice u ) water i n → ( Vec u ) {
    : i all * n n
    : ( Vec u ) near ( vec_zeroed [u] all )
    : ( Slice u ) ns ( slice_from_vec [u] near )
    : i reach 3
    : ~ i k 0
    ~ < k all {
        : i h + # i ( slice_at [u] land * 2 k ) << # i ( slice_at [u] land + * 2 k 1 ) 8
        : i w + # i ( slice_at [u] water * 2 k ) << # i ( slice_at [u] water + * 2 k 1 ) 8
        ? > w h { ( slice_put [u] ns k # u 1 ) } {}
        = k + k 1
    }
    : ( Vec u ) out ( vec_zeroed [u] * 2 all )
    // a row's places that are near, one way and then the other
    : ( Vec u ) row ( vec_zeroed [u] all )
    : ( Slice u ) rs ( slice_from_vec [u] row )
    : ~ i y 0
    ~ < y n {
        : ~ i since 1000
        : ~ i x 0
        ~ < x n { = since ? != 0 # i ( slice_at [u] ns + * y n x ) 0 + since 1 ? <= since reach { ( slice_put [u] rs + * y n x # u 1 ) } {} = x + x 1 }
        = since 1000
        ~ > x 0 { = x - x 1 = since ? != 0 # i ( slice_at [u] ns + * y n x ) 0 + since 1 ? <= since reach { ( slice_put [u] rs + * y n x # u 1 ) } {} }
        = y + y 1
    }
    = k 0
    ~ < k all {
        : i r / k n
        : ~ b is F
        : ~ i j ? < r reach 0 - r reach
        ~ & ! is & <= j + r reach < j n { ? != 0 # i ( slice_at [u] rs + * j n % k n ) { = is T } {} = j + j 1 }
        ? is { ( vec_put [u] out * 2 k ( slice_at [u] water * 2 k ) ) ( vec_put [u] out + * 2 k 1 ( slice_at [u] water + * 2 k 1 ) ) } {}
        = k + k 1
    }
    ^ out
}

// How much of three of the four layers is at each place, 6 bits; the fourth is the rest.
@ __covers ( Slice u ) s → ( Vec u ) {
    : i n / ( slice_len [u] s ) 4
    : ( Vec u ) out ( vec_with_cap [u] * 3 n )
    : ~ i c 0
    ~ < c 4 {
        ? != c 1 { : ~ i k c ~ < k * 4 n { ( vec_push [u] out # u >> # i ( slice_at [u] s k ) 2 ) = k + k 4 } } {}
        = c + c 1
    }
    ^ out
}

// Trees by their squares, sorted: the step to the next one's z (14 bits: low bytes, high
// ones), x (12 bits: high eight, low four), forms, sizes.
@ __woods ( Slice u ) from ( Slice u ) at → ( Vec u ) {
    : i squares - / ( slice_len [u] from ) 4 1
    : i n / ( slice_len [u] at ) 8
    : ( Vec i ) order ( vec_with_cap [i] n )
    : ( Vec i ) steps ( vec_with_cap [i] n )
    : ~ i q 0
    ~ < q squares {
        : i a ( __four from q )
        : i z ( __four from + q 1 )
        : ( Vec i ) mine ( vec_with_cap [i] - z a )
        : ~ i k a
        ~ < k z { ( vec_push [i] mine | << ( __pair at + * 8 k 2 ) 32 k ) = k + k 1 }
        ( sort_by [i] mine \ i x i y → i { ^ ? < x y -1 ? > x y 1 0 } )
        : ~ i was 0
        ~ x mine {
            : i here >> >> x 32 2
            ( vec_push [i] order & x 4294967295 )
            ( vec_push [i] steps - here was )
            = was here
        }
        = q + q 1
    }
    : ( Vec u ) out ( vec_with_cap [u] * 6 n )
    ~ s0 steps { ( vec_push [u] out # u & s0 255 ) }
    ~ s0 steps { ( vec_push [u] out # u >> s0 8 ) }
    ~ k order { ( vec_push [u] out ( slice_at [u] at + * 8 k 1 ) ) }
    ~ k order { ( vec_push [u] out # u >> # i ( slice_at [u] at * 8 k ) 4 ) }
    ~ k order { ( vec_push [u] out ( slice_at [u] at + * 8 k 4 ) ) }
    ~ k order { ( vec_push [u] out ( slice_at [u] at + * 8 k 5 ) ) }
    ^ out
}

@ __pair ( Slice u ) s i at → i { ^ + # i ( slice_at [u] s at ) << # i ( slice_at [u] s + at 1 ) 8 }

@ __four ( Slice u ) s i k → i { ^ + ( __pair s * 4 k ) << ( __pair s + * 4 k 2 ) 16 }

@ __skin ( Slice u ) s → ( Vec u ) {
    : i wide # i ( float_floor + 0.5 ( float_sqrt / # f ( slice_len [u] s ) 3.0 ) )
    ^ ( jpeg_encode ( image_of wide wide 3 ( slice_to_vec [u] s ) ) 88 )
}

// The world as it goes over a network.
@ fly_wire FlyPack w → ( Vec u ) {
    : i places . w n
    : ( Slice u ) all ( slice_from_vec [u] . w data )
    : i lists ( vec_len [i] . w starts )
    : ~ String head ( string_clone . w head )
    ( string_push_str head `,"whole":` )
    ( string_push_int head ( slice_len [u] all ) )
    ( string_push_str head `,"wire":[` )
    : ( Vec i ) every ( vec_new [i] )
    // (of a corner: its place, how open it lies, its normal, how far across; its colour, how far along)
    : ( Vec i ) corner ( vec_new [i] )
    ( vec_push [i] corner 240 ) ( vec_push [i] corner 255 ) ( vec_push [i] corner 240 ) ( vec_push [i] corner 255 ) ( vec_push [i] corner 240 ) ( vec_push [i] corner 255 ) ( vec_push [i] corner 0 ) ( vec_push [i] corner 255 )
    ( vec_push [i] corner 248 ) ( vec_push [i] corner 248 ) ( vec_push [i] corner 248 )
    : ( Vec u ) data ( vec_new [u] )
    : ~ i k 0
    ~ < k lists {
        : i a ( vec_at [i] . w starts k )
        : i z ? < + k 1 lists ( vec_at [i] . w starts + k 1 ) ( slice_len [u] all )
        : ( Slice u ) s ( slice_window [u] all a - z a )
        : i before ( vec_len [u] data )
        : b skin & >= k 3 < k - lists 7
        ? skin { ( vec_extend [u] data ( __skin ( slice_window [u] s 0 ( __square_bytes ( slice_len [u] s ) ) ) ) ) } {
            : i late - - lists 1 k
            : ( Vec u ) laid ? == k 0 ( __slopes s places ) ? == k 1 {
                : ( Vec u ) wet ( __wet all s places )
                ( __slopes ( slice_from_vec [u] wet ) places )
            } ? == k 2 ( __covers ( slice_window [u] s 0 * 4 * places places ) ) ? == late 0 ( __planes s 8 every ) ? == late 6 ( __planes s 2 every ) ? == late 5 ( __planes s 20 every ) ? == late 3 ( __planes s 16 corner ) ? == late 1 ( __woods ( slice_window [u] all ( vec_at [i] . w starts - k 1 ) - a ( vec_at [i] . w starts - k 1 ) ) s ) ( __planes s 4 every )
            ?? ( zlib_compress laid ) { T c → { ( vec_extend [u] data c ) } F _ → {} }
        }
        ? > k 0 { ( string_push_str head `,` ) } {}
        ( string_push_int head - ( vec_len [u] data ) before )
        = k + k 1
    }
    ( string_push_str head `]` )
    ^ ( _fly_whole head data )
}

// The bytes of a square picture of three channels that lies in `n` bytes, and some beyond.
@ __square_bytes i n → i { : i w # i ( float_floor ( float_sqrt / # f n 3.0 ) ) ^ * 3 * w w }
