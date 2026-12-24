// tests/yuv.nu — planes to pictures (src/yuv.nu), checked against values
// worked out by hand. Prints one line a check and FAIL where one is wrong;
// exits 1 then.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `src/core.nu`
$ `src/yuv.nu`

: Tally { i bad }

@ is inout Tally t s what i got i want → v {
    ( nurl_print ? == got want `  ok   ` `  FAIL ` )
    ( nurl_print what )
    ? != got want {
        ( nurl_print `: ` ) ( nurl_print ( nurl_str_int got ) )
        ( nurl_print `, wanted ` ) ( nurl_print ( nurl_str_int want ) )
        = . t bad + . t bad 1
    } {}
    ( nurl_print `\n` )
}

@ bytes s list → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ( Slice u ) b ( slice_of_str list )
    : ~ i v -1
    : ~ i k 0
    ~ <= k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? & >= c 48 <= c 57 { = v + * ? < v 0 0 v 10 - c 48 } {
            ? >= v 0 { ( vec_push [u] out # u v ) } {}
            = v -1
        }
        = k + k 1
    }
    ^ out
}

@ rgb_at Image im i x i y → i {
    ^ + + * ( image_get im x y 0 ) 1000000 * ( image_get im x y 1 ) 1000 ( image_get im x y 2 )
}

// One pixel of 4:4:4 through a matrix.
@ pixel i y i cb i cr YuvMatrix m → i {
    : ( Vec u ) d ( vec_new [u] )
    ( vec_push [u] d # u y ) ( vec_push [u] d # u cb ) ( vec_push [u] d # u cr )
    : ( Slice u ) s ( slice_from_vec [u] d )
    : YuvPic f @ YuvPic { 1 1 3 8 1 1 @ YuvPlane { 0 1 1 1 1 1 } @ YuvPlane { 1 1 1 1 1 1 } @ YuvPlane { 2 1 1 1 1 1 } }
    ^ ( rgb_at ( yuv_image f s s s m 0 F ) 0 0 )
}

@ grey_pic i w i h → YuvPic {
    : YuvPlane p @ YuvPlane { 0 w w h 1 1 }
    ^ @ YuvPic { w h 1 8 1 1 p p p }
}

@ main → i {
    : ~ Tally t @ Tally { 0 }
    ( nurl_print `matrices\n` )
    : YuvMatrix hd ( yuv_matrix 1 F )
    : YuvMatrix sd ( yuv_matrix 6 F )
    : YuvMatrix jf ( yuv_matrix 5 T )
    ( is t `studio black is black` ( pixel 16 128 128 hd ) 0 )
    ( is t `studio white is white` ( pixel 235 128 128 hd ) 255255255 )
    ( is t `below black stays black` ( pixel 0 128 128 hd ) 0 )
    ( is t `mid grey, full range` ( pixel 128 128 128 jf ) 128128128 )
    // the coded values of pure red, green and blue, rounded, give them back
    ( is t `BT.709 red` ( pixel 63 102 240 hd ) 255001000 )
    ( is t `BT.601 red` ( pixel 81 90 240 sd ) 254000000 )
    ( is t `BT.601 blue` ( pixel 41 240 110 sd ) 255 )
    ( is t `JFIF blue` ( pixel 29 255 107 jf ) 254 )
    ( is t `an unknown code reads as BT.709` ( pixel 63 102 240 ( yuv_matrix 2 F ) ) 255001000 )

    ( nurl_print `turning\n` )
    // 1 2 3
    // 4 5 6
    : ( Vec u ) six ( bytes `1 2 3 4 5 6` )
    : ( Slice u ) s ( slice_from_vec [u] six )
    : YuvPic p ( grey_pic 3 2 )
    : YuvMatrix full ( yuv_jfif )
    : Image r0 ( yuv_image p s s s full 0 F )
    : Image r1 ( yuv_image p s s s full 1 F )
    : Image r2 ( yuv_image p s s s full 2 F )
    : Image r3 ( yuv_image p s s s full 3 F )
    : Image m0 ( yuv_image p s s s full 0 T )
    : Image m1 ( yuv_image p s s s full 1 T )
    ( is t `a quarter turn swaps the sides` + * . r1 width 10 . r1 height 23 )
    // clockwise: the first column, from the bottom, becomes the top row
    ( is t `0: top left, top right` + * ( image_get r0 0 0 0 ) 10 ( image_get r0 2 0 0 ) 13 )
    ( is t `90: top left, top right` + * ( image_get r1 0 0 0 ) 10 ( image_get r1 1 0 0 ) 41 )
    ( is t `90: bottom left, right` + * ( image_get r1 0 2 0 ) 10 ( image_get r1 1 2 0 ) 63 )
    ( is t `180: top left, top right` + * ( image_get r2 0 0 0 ) 10 ( image_get r2 2 0 0 ) 64 )
    ( is t `270: top left, top right` + * ( image_get r3 0 0 0 ) 10 ( image_get r3 1 0 0 ) 36 )
    ( is t `mirrored: top left, right` + * ( image_get m0 0 0 0 ) 10 ( image_get m0 2 0 0 ) 31 )
    ( is t `90 then mirrored: top left, right` + * ( image_get m1 0 0 0 ) 10 ( image_get m1 1 0 0 ) 14 )

    ( nurl_print `averaging\n` )
    : ( Vec u ) grid ( bytes `0 10 20 30  40 50 60 70  80 90 100 110  120 130 140 150` )
    : ( Slice u ) g ( slice_from_vec [u] grid )
    : YuvPic q ( grey_pic 4 4 )
    : YuvSmall half ( yuv_shrink q g g g 2 2 )
    ( is t `4 to 2: mean of the first four` # i ( vec_at [u] . half data 0 ) 25 )
    ( is t `4 to 2: mean of the last four` # i ( vec_at [u] . half data 3 ) 125 )
    // boxes of 4/3 samples; the middle one takes 2/3 of samples 1 and 2 each
    // way: (50 + 60 + 90 + 100) / 4
    : YuvSmall three ( yuv_shrink q g g g 3 3 )
    ( is t `4 to 3: a box over parts of samples` # i ( vec_at [u] . three data 4 ) 75 )
    : YuvSmall one ( yuv_shrink q g g g 1 1 )
    ( is t `4 to 1: the mean of all` # i ( vec_at [u] . one data 0 ) 75 )

    : i long 70000
    : ( Vec u ) row ( vec_new [u] )
    ~ < ( vec_len [u] row ) long { ( vec_push [u] row # u 255 ) }
    : ( Slice u ) l ( slice_from_vec [u] row )
    : YuvSmall dot ( yuv_shrink ( grey_pic long 1 ) l l l 1 1 )
    ( is t `70000 white samples to 1: white` # i ( vec_at [u] . dot data 0 ) 255 )
    : i high 17000000
    : ( Vec u ) pile ( vec_zeroed [u] high )
    : ( Slice u ) c ( slice_from_vec [u] pile )
    : ~ i k 0
    ~ < k high { ( slice_put [u] c k # u 255 ) = k + k 1 }
    : YuvSmall top ( yuv_shrink ( grey_pic 1 high ) c c c 1 1 )
    ( is t `17 million rows of them to 1: white` # i ( vec_at [u] . top data 0 ) 255 )

    ( nurl_print `more than eight bits\n` )
    // 1023 and 512 and 2 of 10 bits, low byte first
    : ( Vec u ) deep ( bytes `255 3 0 2 2 0` )
    : ( Slice u ) d ( slice_from_vec [u] deep )
    : YuvPlane dp @ YuvPlane { 0 6 3 1 1 1 }
    : Image di ( yuv_image @ YuvPic { 3 1 1 10 1 1 dp dp dp } d d d full 0 F )
    ( is t `10 bits: the top` ( image_get di 0 0 0 ) 255 )
    ( is t `10 bits: the middle` ( image_get di 1 0 0 ) 128 )
    ( is t `10 bits: rounded, not cut` ( image_get di 2 0 0 ) 1 )
    ^ ? > . t bad 0 1 0
}
