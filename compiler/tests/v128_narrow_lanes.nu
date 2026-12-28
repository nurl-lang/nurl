// v128_narrow_lanes.nu — the v128 primitives on 8- and 16-bit lanes against
// the same worked out one lane at a time, and the checked loads and stores,
// of one register and of four rows (AGORA-1651).
//
// Random vectors, with the ends of each range mixed in: every lane of every
// primitive has to be what plain arithmetic gives.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/panic.nu`

: Tally { i bad }

// xorshift: the same numbers on every run
@ next inout i s → i {
    = s ^^ s << s 13
    = s ^^ s & >> s 7 144115188075855871
    = s ^^ s << s 17
    ^ s
}

@ fill inout i seed → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k 32 {
        : i r & ( next seed ) 1023
        // one in four is an end of the range of a byte
        ( vec_push [u] v # u ? < r 768 r ? < r 832 0 ? < r 896 255 ? < r 960 127 128 )
        = k + k 1
    }
    ^ v
}

@ u8_of ( Slice u ) v i k → i { ^ ( slice_byte v k ) }

@ s16_of ( Slice u ) v i k → i { ^ - ^^ ( slice_u16_le v * 2 k ) 32768 32768 }

@ s32_of ( Slice u ) v i k → i { ^ - ^^ ( slice_u32_le v * 4 k ) 2147483648 2147483648 }

@ hold i x i low i high → i { ^ ? < x low low ? > x high high x }

@ report inout Tally t s name i lane i got i want → v {
    = . t bad + . t bad 1
    ? > . t bad 20 { ^ } {}
    ( nurl_print `FAIL ` ) ( nurl_print name ) ( nurl_print ` lane ` ) ( nurl_print ( nurl_str_int lane ) )
    ( nurl_print `: ` ) ( nurl_print ( nurl_str_int got ) ) ( nurl_print `, wanted ` ) ( nurl_print ( nurl_str_int want ) ) ( nurl_print `\n` )
}

@ same8 inout Tally t s name v128 got ( Vec i ) want → v {
    : ( Vec u ) out ( vec_zeroed [u] 16 )
    ( slice_put_v128 ( slice_from_vec [u] out ) 0 got )
    : ~ i k 0
    ~ < k 16 {
        : i g # i ( vec_at [u] out k )
        ? != g & ( vec_at [i] want k ) 255 { ( report t name k g & ( vec_at [i] want k ) 255 ) } {}
        = k + k 1
    }
}

@ same16 inout Tally t s name v128 got ( Vec i ) want → v {
    : ( Vec u ) out ( vec_zeroed [u] 16 )
    ( slice_put_v128 ( slice_from_vec [u] out ) 0 got )
    : ~ i k 0
    ~ < k 8 {
        : i g ( slice_u16_le ( slice_from_vec [u] out ) * 2 k )
        ? != g & ( vec_at [i] want k ) 65535 { ( report t name k g & ( vec_at [i] want k ) 65535 ) } {}
        = k + k 1
    }
}

@ same32 inout Tally t s name v128 got ( Vec i ) want → v {
    : ~ i k 0
    ~ < k 4 {
        : i g # i ( nurl_v128_get32 got k )
        ? != g & ( vec_at [i] want k ) 4294967295 { ( report t name k g & ( vec_at [i] want k ) 4294967295 ) } {}
        = k + k 1
    }
}

@ each i n ( @ i i ) f → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] out ( f k ) ) = k + k 1 }
    ^ out
}

@ bytes_round inout Tally t ( Slice u ) s v128 a v128 b → v {
    ( same8 t `sub8` ( nurl_v128_sub8 a b ) ( each 16 \ i k → i { ^ - ( u8_of s k ) ( u8_of s + 16 k ) } ) )
    ( same8 t `adds8u` ( nurl_v128_adds8u a b ) ( each 16 \ i k → i { ^ ( hold + ( u8_of s k ) ( u8_of s + 16 k ) 0 255 ) } ) )
    ( same8 t `subs8u` ( nurl_v128_subs8u a b ) ( each 16 \ i k → i { ^ ( hold - ( u8_of s k ) ( u8_of s + 16 k ) 0 255 ) } ) )
    ( same8 t `min8u` ( nurl_v128_min8u a b ) ( each 16 \ i k → i { : i x ( u8_of s k ) : i y ( u8_of s + 16 k ) ^ ? < x y x y } ) )
    ( same8 t `max8u` ( nurl_v128_max8u a b ) ( each 16 \ i k → i { : i x ( u8_of s k ) : i y ( u8_of s + 16 k ) ^ ? > x y x y } ) )
    ( same8 t `avg8u` ( nurl_v128_avg8u a b ) ( each 16 \ i k → i { ^ >> + + ( u8_of s k ) ( u8_of s + 16 k ) 1 1 } ) )
    ( same8 t `eq8` ( nurl_v128_eq8 a b ) ( each 16 \ i k → i { ^ ? == ( u8_of s k ) ( u8_of s + 16 k ) 255 0 } ) )
    ( same8 t `unpacklo8` ( nurl_v128_unpacklo8 a b ) ( each 16 \ i k → i { ^ ( u8_of s + / k 2 * 16 & k 1 ) } ) )
    ( same8 t `unpackhi8` ( nurl_v128_unpackhi8 a b ) ( each 16 \ i k → i { ^ ( u8_of s + + 8 / k 2 * 16 & k 1 ) } ) )
    ( same8 t `shuffle8` ( nurl_v128_shuffle8 a b ) ( each 16 \ i k → i { ^ ( u8_of s & ( u8_of s + 16 k ) 15 ) } ) )
    ( same8 t `shuffle8, a constant order` ( nurl_v128_shuffle8 a ( nurl_v128_set64 0x08090a0b0c0d0e0f 0x0001020304050607 ) ) ( each 16 \ i k → i { ^ ( u8_of s - 15 k ) } ) )
    ( same8 t `packus16` ( nurl_v128_packus16 a b ) ( each 16 \ i k → i { ^ ( hold ( s16_of s k ) 0 255 ) } ) )
}

@ words_round inout Tally t ( Slice u ) s v128 a v128 b → v {
    ( same16 t `add16` ( nurl_v128_add16 a b ) ( each 8 \ i k → i { ^ + ( s16_of s k ) ( s16_of s + 8 k ) } ) )
    ( same16 t `sub16` ( nurl_v128_sub16 a b ) ( each 8 \ i k → i { ^ - ( s16_of s k ) ( s16_of s + 8 k ) } ) )
    ( same16 t `mul16` ( nurl_v128_mul16 a b ) ( each 8 \ i k → i { ^ * ( s16_of s k ) ( s16_of s + 8 k ) } ) )
    ( same16 t `min16` ( nurl_v128_min16 a b ) ( each 8 \ i k → i { : i x ( s16_of s k ) : i y ( s16_of s + 8 k ) ^ ? < x y x y } ) )
    ( same16 t `max16` ( nurl_v128_max16 a b ) ( each 8 \ i k → i { : i x ( s16_of s k ) : i y ( s16_of s + 8 k ) ^ ? > x y x y } ) )
    ( same16 t `eq16` ( nurl_v128_eq16 a b ) ( each 8 \ i k → i { ^ ? == ( s16_of s k ) ( s16_of s + 8 k ) 65535 0 } ) )
    ( same16 t `eq16, all alike` ( nurl_v128_eq16 a a ) ( each 8 \ i k → i { ^ 65535 } ) )
    ( same32 t `eq32` ( nurl_v128_eq32 a b ) ( each 4 \ i k → i { ^ ? == ( s32_of s k ) ( s32_of s + 4 k ) 4294967295 0 } ) )
    ( same32 t `eq32, all alike` ( nurl_v128_eq32 a a ) ( each 4 \ i k → i { ^ 4294967295 } ) )
    ( same16 t `gt16` ( nurl_v128_gt16 a b ) ( each 8 \ i k → i { ^ ? > ( s16_of s k ) ( s16_of s + 8 k ) 65535 0 } ) )
    ( same16 t `unpacklo16` ( nurl_v128_unpacklo16 a b ) ( each 8 \ i k → i { ^ ( s16_of s + / k 2 * 8 & k 1 ) } ) )
    ( same16 t `unpackhi16` ( nurl_v128_unpackhi16 a b ) ( each 8 \ i k → i { ^ ( s16_of s + + 4 / k 2 * 8 & k 1 ) } ) )
    ( same16 t `packs32` ( nurl_v128_packs32 a b ) ( each 8 \ i k → i { ^ ( hold ( s32_of s k ) -32768 32767 ) } ) )
    ( same32 t `gt32` ( nurl_v128_gt32 a b ) ( each 4 \ i k → i { ^ ? > ( s32_of s k ) ( s32_of s + 4 k ) 4294967295 0 } ) )
    ( same32 t `madd16` ( nurl_v128_madd16 a b ) ( each 4 \ i k → i {
        ^ + * ( s16_of s * 2 k ) ( s16_of s + 8 * 2 k ) * ( s16_of s + 1 * 2 k ) ( s16_of s + 9 * 2 k )
    } ) )
}

@ shift_round inout Tally t ( Slice u ) s v128 a i n → v {
    : i h & n 15
    : i w & n 31
    ( same16 t `shl16` ( nurl_v128_shl16 a n ) ( each 8 \ i k → i { ^ << ( s16_of s k ) h } ) )
    ( same16 t `shr16` ( nurl_v128_shr16 a n ) ( each 8 \ i k → i { ^ >> & ( s16_of s k ) 65535 h } ) )
    ( same16 t `sra16` ( nurl_v128_sra16 a n ) ( each 8 \ i k → i { ^ >> ( s16_of s k ) h } ) )
    ( same32 t `shl32` ( nurl_v128_shl32 a n ) ( each 4 \ i k → i { ^ << ( s32_of s k ) w } ) )
    ( same32 t `shr32` ( nurl_v128_shr32 a n ) ( each 4 \ i k → i { ^ >> & ( s32_of s k ) 4294967295 w } ) )
    ( same32 t `sra32` ( nurl_v128_sra32 a n ) ( each 4 \ i k → i { ^ >> ( s32_of s k ) w } ) )
    ( same16 t `bcast16` ( nurl_v128_bcast16 - n 20 ) ( each 8 \ i k → i { ^ - n 20 } ) )
}

@ views inout Tally t ( Slice u ) s → v {
    ( same8 t `slice_v128` ( slice_v128 s 5 ) ( each 16 \ i k → i { ^ ( u8_of s + 5 k ) } ) )
    ( same8 t `slice_v128_low8` ( slice_v128_low8 s 3 ) ( each 16 \ i k → i { ^ ? < k 8 ( u8_of s + 3 k ) 0 } ) )
    ( same8 t `slice_v128_low4` ( slice_v128_low4 s 7 ) ( each 16 \ i k → i { ^ ? < k 4 ( u8_of s + 7 k ) 0 } ) )
    : ( Vec u ) out ( vec_zeroed [u] 32 )
    : ( Slice u ) o ( slice_from_vec [u] out )
    ( slice_put_v128 o 16 ( slice_v128 s 0 ) )
    ( slice_put_v128_low8 o 1 ( slice_v128 s 8 ) )
    ( slice_put_v128_low4 o 10 ( slice_v128 s 12 ) )
    ( same8 t `stores, low half` ( slice_v128 o 0 ) ( each 16 \ i k → i { ^ ? & >= k 1 < k 9 ( u8_of s + 7 k ) ? & >= k 10 < k 14 ( u8_of s + 2 k ) 0 } ) )
    ( same8 t `stores, high half` ( slice_v128 o 16 ) ( each 16 \ i k → i { ^ ( u8_of s k ) } ) )
    : ( Vec i16 ) h ( vec_new [i16] )
    : ( Vec i32 ) w ( vec_new [i32] )
    : ~ i k 0
    ~ < k 12 { ( vec_push [i16] h # i16 - * k 1000 6000 ) ( vec_push [i32] w # i32 - * k 100000 600000 ) = k + k 1 }
    ( same16 t `slice_v128_i16` ( slice_v128_i16 ( slice_from_vec [i16] h ) 3 ) ( each 8 \ i j → i { ^ - * + j 3 1000 6000 } ) )
    ( same32 t `slice_v128_i32` ( slice_v128_i32 ( slice_from_vec [i32] w ) 5 ) ( each 4 \ i j → i { ^ - * + j 5 100000 600000 } ) )
    ( slice_put_v128_i16 ( slice_from_vec [i16] h ) 4 ( slice_v128_i16 ( slice_from_vec [i16] h ) 0 ) )
    ( slice_put_v128_i32 ( slice_from_vec [i32] w ) 8 ( slice_v128_i32 ( slice_from_vec [i32] w ) 0 ) )
    ? | != # i ( vec_at [i16] h 11 ) 1000 != # i ( vec_at [i32] w 11 ) -300000 { ( report t `typed stores` 11 # i ( vec_at [i16] h 11 ) 1000 ) } {}
}

// Four rows of `wide` bytes from `off` on, `stride` apart.
@ rows inout Tally t ( Slice u ) s i wide V128x4 x i off i stride → v {
    ( same8 t `first row` . x a ( each 16 \ i k → i { ^ ? < k wide ( u8_of s + off k ) 0 } ) )
    ( same8 t `second row` . x b ( each 16 \ i k → i { ^ ? < k wide ( u8_of s + + off stride k ) 0 } ) )
    ( same8 t `third row` . x c ( each 16 \ i k → i { ^ ? < k wide ( u8_of s + + off * 2 stride k ) 0 } ) )
    ( same8 t `fourth row` . x d ( each 16 \ i k → i { ^ ? < k wide ( u8_of s + + off * 3 stride k ) 0 } ) )
}

@ four_rows inout Tally t ( Slice u ) s i seed → v {
    // 32 bytes: the last row ends with the view
    ( rows t s 16 ( slice_v128x4 s 1 5 ) 1 5 )
    ( rows t s 8 ( slice_v128x4_low8 s 3 7 ) 3 7 )
    ( rows t s 4 ( slice_v128x4_low4 s 1 9 ) 1 9 )
    ( rows t s 8 ( slice_v128x4_low8 s 24 0 ) 24 0 )
    // and stored: the rows as they were, and nothing beside them
    : ( Vec u ) out ( vec_zeroed [u] 160 )
    : ( Slice u ) o ( slice_from_vec [u] out )
    : i at & seed 7
    : V128x4 x ( slice_v128x4 s 0 5 )
    ( slice_put_v128x4 o at 35 x )
    ( rows t o 16 x at 35 )
    ( slice_put_v128x4_low8 o + at 17 35 ( slice_v128x4_low8 s 1 6 ) )
    ( rows t o 8 ( slice_v128x4_low8 s 1 6 ) + at 17 35 )
    : ~ i last 0
    : ~ i k 0
    ~ < k 160 {
        : i col ? < k at -1 % - k at 35
        ? & | < col 0 | == col 16 >= col 25 != 0 ( u8_of o k ) { = last + last 1 } {}
        = k + k 1
    }
    ( slice_put_v128x4_low4 o at 35 ( slice_v128x4_low4 s 2 3 ) )
    ( rows t o 4 ( slice_v128x4_low4 s 2 3 ) at 35 )
    ? != last 0 { ( report t `beside the rows` 0 last 0 ) } {}
    // a hint reads nothing, wherever it points
    ( slice_prefetch s 0 )
    ( slice_prefetch s -4096 )
    ( slice_prefetch s 4611686018427387904 )
}

// Rows that do not all lie in the view are refused before any is read.
@ refused inout Tally t s name ( @ V128x4 ) load → v {
    ?? ( recover \ → v { : V128x4 _x ( load ) } ) {
        F _ → { ( nurl_print name ) ( nurl_print `: refused\n` ) }
        T _ → { ( report t name 0 0 1 ) }
    }
}

@ bounds inout Tally t → v {
    : ( Vec u ) v ( vec_zeroed [u] 64 )
    ( refused t `a row past the end` \ → V128x4 { ^ ( slice_v128x4 ( slice_from_vec [u] v ) 1 16 ) } )
    ( refused t `an offset before the view` \ → V128x4 { ^ ( slice_v128x4_low8 ( slice_from_vec [u] v ) -1 8 ) } )
    ( refused t `rows going back` \ → V128x4 { ^ ( slice_v128x4_low8 ( slice_from_vec [u] v ) 48 -8 ) } )
    ( refused t `a stride that would wrap` \ → V128x4 { ^ ( slice_v128x4_low4 ( slice_from_vec [u] v ) 0 6148914691236517206 ) } )
    ( refused t `an offset that would wrap` \ → V128x4 { ^ ( slice_v128x4_low4 ( slice_from_vec [u] v ) 9223372036854775807 1 ) } )
}

@ main → i {
    : ~ Tally t @ Tally { 0 }
    : ~ i seed 88172645463325252
    : ~ i round 0
    ~ < round 200 {
        : ( Vec u ) v ( fill seed )
        : ( Slice u ) s ( slice_from_vec [u] v )
        : v128 a ( slice_v128 s 0 )
        : v128 b ( slice_v128 s 16 )
        ( bytes_round t s a b )
        ( words_round t s a b )
        ( shift_round t s a & round 63 )
        ( views t s )
        ( four_rows t s seed )
        = round + round 1
    }
    ( bounds t )
    ( nurl_print ? == . t bad 0 `every lane agrees\n` `some lanes differ\n` )
    ^ ? == . t bad 0 0 1
}
