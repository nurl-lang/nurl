// model3d/gltf_meshopt.nu — the bitstreams of EXT_meshopt_compression and
// KHR_meshopt_compression: vertices (versions 0 and 1), triangles (0 and 1),
// index sequences, and the four filters.
//
//   ( _meshopt_unpack packed count stride mode filter ) → ( Vec u )
//
// count · stride bytes, or none where the data is not whole. Bytes past the end
// of `packed` read as 0, and where the reading ended is what tells.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`

@ _meshopt_unpack ( Slice u ) packed i count i stride s mode s filter → ( Vec u ) {
    : ( Vec u ) none ( vec_new [u] )
    // bounded: its caller has asked for count times stride
    : ( Vec u ) out ( vec_zeroed [u] * count stride )
    : ( Slice u ) o ( slice_from_vec [u] out )
    ? != 0 ( nurl_str_eq mode `ATTRIBUTES` ) {
        ? | > stride 256 != 0 % stride 4 { ^ none } {}
        ? ( __vertices packed count stride o ) {} { ^ none }
        ? | == 0 ( nurl_str_len filter ) != 0 ( nurl_str_eq filter `NONE` ) { ^ out } {}
        ? != 0 ( nurl_str_eq filter `OCTAHEDRAL` ) { ? | == stride 4 == stride 8 { ( __octahedral o stride ) ^ out } {} } {}
        ? != 0 ( nurl_str_eq filter `QUATERNION` ) { ? == stride 8 { ( __quaternion o ) ^ out } {} } {}
        ? != 0 ( nurl_str_eq filter `EXPONENTIAL` ) { ( __exponential o ) ^ out } {}
        ? != 0 ( nurl_str_eq filter `COLOR` ) { ? | == stride 4 == stride 8 { ( __colour o stride ) ^ out } {} } {}
        ^ none
    } {}
    ? | == stride 2 == stride 4 {} { ^ none }
    ? != 0 ( nurl_str_eq mode `TRIANGLES` ) {
        ? & == 0 % count 3 ( __triangles packed count stride o ) { ^ out } {}
        ^ none
    } {}
    ? != 0 ( nurl_str_eq mode `INDICES` ) {
        ? ( __sequence packed count stride o ) { ^ out } {}
    } {}
    ^ none
}

inline @ __dezig i v → i { ^ ^^ >> v 1 - 0 & v 1 }

// ── vertices ──

// Sixteen deltas of `bits` bits each: those that are all ones stand for a byte
// that follows.
inline @ __group ( Slice u ) src inout i at ( Slice u ) to i bits → v {
    : i head * 2 bits
    : i per / 8 bits
    : i ones - << 1 bits 1
    : ~ i more + at head
    : ~ i m 0
    ~ < m 16 {
        : i byte ( slice_byte src + at / m per )
        : i k & m - per 1
        // one bit: the lowest first; two and four: the highest first
        : i shift ? == bits 1 k - - 8 bits * k bits
        : i v & >> byte shift ones
        ? == v ones { ( slice_put [u] to m # u ( slice_byte src more ) ) = more + more 1 } { ( slice_put [u] to m # u v ) }
        = m + m 1
    }
    = at more
}

@ __vertices ( Slice u ) src i count i stride ( Slice u ) out → b {
    : i n ( slice_len [u] src )
    : i first ( slice_byte src 0 )
    ? | == first 160 == first 161 {} { ^ F }
    : b v1 == first 161
    : i most ? < & / 8192 stride -16 256 & / 8192 stride -16 256
    : i tail ? v1 + stride / stride 4 stride
    : i padded ? v1 ? > tail 24 tail 24 ? > tail 32 tail 32
    ? < n + 1 padded { ^ == count 0 } {}
    : i end - n padded
    // bounded: one row, 256 bytes
    : ( Vec u ) last__v ( slice_to_vec [u] ( slice_window [u] src - n tail stride ) )
    : ( Slice u ) last ( slice_from_vec [u] last__v )
    : ( Slice u ) modes ( slice_window [u] src + - n tail stride - tail stride )
    // bounded: a block, 70 kB
    : ( Vec u ) deltas__v ( vec_zeroed [u] * + most 16 stride )
    : ( Slice u ) deltas ( slice_from_vec [u] deltas__v )
    : ~ i at 1
    : ~ i base 0
    ~ < base count {
        : i these ? < - count base most - count base most
        : i groups / + these 15 16
        : i header / + groups 3 4
        : i control at
        ? v1 { = at + at / stride 4 } {}
        : ~ i b0 0
        ~ < b0 stride {
            : ( Slice u ) to ( slice_window [u] deltas * b0 + most 16 + most 16 )
            : i mode ? v1 & >> ( slice_byte src + control / b0 4 ) * 2 & b0 3 3 0
            ? == mode 2 {
                : ~ i k 0
                ~ < k these { ( slice_put [u] to k # u 0 ) = k + k 1 }
            } ? == mode 3 {
                ? > + at these end { ^ F } {}
                : i _c ( slice_copy [u] to ( slice_window [u] src at these ) )
                = at + at these
            } {
                : i bits at
                = at + at header
                ? > at end { ^ F } {}
                : ~ i g 0
                ~ < g groups {
                    : i code & >> ( slice_byte src + bits / g 4 ) * 2 & g 3 3
                    : i wide ? v1 + - code 1 mode code  // 0 1 2 3 of: none, 1, 2, 4, 8 bits
                    : ( Slice u ) sixteen ( slice_window [u] to * 16 g 16 )
                    : i width ? v1 ? == wide -1 0 << 1 wide ? == code 0 0 << 1 code
                    ? == width 0 {
                        : ~ i k 0
                        ~ < k 16 { ( slice_put [u] sixteen k # u 0 ) = k + k 1 }
                    } ? == width 1 { ( __group src at sixteen 1 ) } ? == width 2 { ( __group src at sixteen 2 ) } ? == width 4 { ( __group src at sixteen 4 ) } {
                        ? > + at 16 end { ^ F } {}
                        ( slice_put_v128 sixteen 0 ( slice_v128 src at ) )
                        = at + at 16
                    }
                    ? > at end { ^ F } {}
                    = g + g 1
                }
            }
            = b0 + b0 1
        }
        : ~ i q 0
        ~ < q stride {
            : i channel ? v1 ( slice_byte modes / q 4 ) 0
            : i kind & channel 3
            ? == kind 3 { ^ F } {}
            : i turn >> channel 4
            : i w + most 16
            : ( Slice u ) d0 ( slice_window [u] deltas * q w w )
            : ( Slice u ) d1 ( slice_window [u] deltas * + q 1 w w )
            : ( Slice u ) d2 ( slice_window [u] deltas * + q 2 w w )
            : ( Slice u ) d3 ( slice_window [u] deltas * + q 3 w w )
            : ~ i l0 ( slice_byte last q )
            : ~ i l1 ( slice_byte last + q 1 )
            : ~ i l2 ( slice_byte last + q 2 )
            : ~ i l3 ( slice_byte last + q 3 )
            : ~ i k 0
            ~ < k these {
                : i a ( slice_byte d0 k )
                : i b2 ( slice_byte d1 k )
                : i c ( slice_byte d2 k )
                : i d ( slice_byte d3 k )
                ? == kind 0 {
                    = l0 & + l0 ( __dezig a ) 255
                    = l1 & + l1 ( __dezig b2 ) 255
                    = l2 & + l2 ( __dezig c ) 255
                    = l3 & + l3 ( __dezig d ) 255
                } ? == kind 1 {
                    : i lo & + | l0 << l1 8 ( __dezig | a << b2 8 ) 65535
                    : i hi & + | l2 << l3 8 ( __dezig | c << d 8 ) 65535
                    = l0 & lo 255 = l1 >> lo 8 = l2 & hi 255 = l3 >> hi 8
                } {
                    : i x | | | a << b2 8 << c 16 << d 24
                    : i y ^^ | | | l0 << l1 8 << l2 16 << l3 24 & | >> x turn << x - 32 turn 4294967295
                    = l0 & y 255 = l1 & >> y 8 255 = l2 & >> y 16 255 = l3 >> y 24
                }
                ( slice_put_u32_le out + * + base k stride q | | | l0 << l1 8 << l2 16 << l3 24 )
                = k + k 1
            }
            ( slice_put [u] last q # u l0 ) ( slice_put [u] last + q 1 # u l1 ) ( slice_put [u] last + q 2 # u l2 ) ( slice_put [u] last + q 3 # u l3 )
            = q + q 4
        }
        = base + base these
    }
    ^ == at end
}

// ── indices ──

// A number of seven bits a byte, the lowest first.
inline @ __leb ( Slice u ) src inout i at → i {
    : ~ i v 0
    : ~ i shift 0
    ~ < shift 35 {
        : i c ( slice_byte src at )
        = at + at 1
        = v | v << & c 127 shift
        ? < c 128 { break } {}
        = shift + shift 7
    }
    ^ & v 4294967295
}

inline @ __put_index ( Slice u ) out i k i stride i v → v {
    ? == stride 4 { ( slice_put_u32_le out * 4 k & v 4294967295 ) } { ( slice_put_u16_le out * 2 k & v 65535 ) }
}

@ __sequence ( Slice u ) src i count i stride ( Slice u ) out → b {
    ? | == ( slice_byte src 0 ) 208 == ( slice_byte src 0 ) 209 {} { ^ F }
    : ~ i at 1
    : ~ i l0 0
    : ~ i l1 0
    : i n ( slice_len [u] src )
    : ~ i k 0
    ~ < k count {
        ? >= at n { ^ F } {}
        : i v ( __leb src at )
        : i d ( __dezig >> v 1 )
        ? == & v 1 0 { = l0 + l0 d ( __put_index out k stride l0 ) } { = l1 + l1 d ( __put_index out k stride l1 ) }
        = k + k 1
    }
    ^ <= at n
}

inline @ __recent ( Slice i ) q i at i back i mask → i { ^ ( slice_at [i] q & - - at 1 back mask ) }

inline @ __remember ( Slice i ) q inout i at i v i mask → v { ( slice_put [i] q & at mask v ) = at & + at 1 mask }

@ __triangles ( Slice u ) src i count i stride ( Slice u ) out → b {
    : i head ( slice_byte src 0 )
    ? | == head 224 == head 225 {} { ^ F }
    : i known ? == head 225 13 15
    : i n ( slice_len [u] src )
    : i tris / count 3
    ? < n + + 1 tris 16 { ^ F } {}
    : ( Slice u ) codes ( slice_window [u] src 1 tris )
    : ( Slice u ) aux ( slice_window [u] src - n 16 16 )
    : ~ i at + 1 tris
    // bounded: 32
    : ( Vec i ) edges__v ( vec_zeroed [i] 32 )
    // bounded: 16
    : ( Vec i ) verts__v ( vec_zeroed [i] 16 )
    : ( Slice i ) edges ( slice_from_vec [i] edges__v )
    : ( Slice i ) verts ( slice_from_vec [i] verts__v )
    : ~ i ea 0
    : ~ i va 0
    : ~ i next 0
    : ~ i last 0
    : ~ i t 0
    ~ < t tris {
        : i code ( slice_at [u] codes t )
        : i b0 >> # i code 4
        : i b1 & # i code 15
        : ~ i a 0
        : ~ i b2 0
        : ~ i c 0
        ? < b0 15 {
            = a ( __recent edges ea * 2 b0 31 )
            = b2 ( __recent edges ea + * 2 b0 1 31 )
            ? & > b1 0 < b1 known { = c ( __recent verts va b1 15 ) } {
                ? == b1 0 { = c next = next + next 1 } ? == b1 13 { = last - last 1 = c last } ? == b1 14 { = last + last 1 = c last } {
                    = last + last ( __dezig ( __leb src at ) )
                    = c last
                }
                ( __remember verts va c 15 )
            }
            ( __remember edges ea b2 31 ) ( __remember edges ea c 31 )
            ( __remember edges ea c 31 ) ( __remember edges ea a 31 )
        } {
            : ~ i e 0
            ? < b1 14 { = e ( slice_byte aux b1 ) } {
                = e ( slice_byte src at )
                = at + at 1
                ? == e 0 { = next 0 } {}
            }
            : i z >> e 4
            : i w & e 15
            ? == b1 15 { = last + last ( __dezig ( __leb src at ) ) = a last } { = a next = next + next 1 }
            : b far >= b1 14
            ? == z 0 { = b2 next = next + next 1 } ? & far == z 15 { = last + last ( __dezig ( __leb src at ) ) = b2 last } { = b2 ( __recent verts va - z 1 15 ) }
            ? == w 0 { = c next = next + next 1 } ? & far == w 15 { = last + last ( __dezig ( __leb src at ) ) = c last } { = c ( __recent verts va - w 1 15 ) }
            ( __remember verts va a 15 )
            ? | == z 0 & far == z 15 { ( __remember verts va b2 15 ) } {}
            ? | == w 0 & far == w 15 { ( __remember verts va c 15 ) } {}
            ( __remember edges ea a 31 ) ( __remember edges ea b2 31 )
            ( __remember edges ea b2 31 ) ( __remember edges ea c 31 )
            ( __remember edges ea c 31 ) ( __remember edges ea a 31 )
        }
        ? > at - n 16 { ^ F } {}
        ( __put_index out * 3 t stride a )
        ( __put_index out + * 3 t 1 stride b2 )
        ( __put_index out + * 3 t 2 stride c )
        = t + t 1
    }
    ^ == at - n 16
}

// ── filters ──

inline @ __s8 ( Slice u ) o i at → i { : i v ( slice_byte o at ) ^ - v * 2 & v 128 }

inline @ __s16 ( Slice u ) o i at → i { : i v ( slice_u16_le o at ) ^ - v * 2 & v 32768 }

// To the nearest whole number, halves away from 0.
inline @ __near f x → i { ^ ? == * 0.0 x 0.0 # i ( float_round ? < x -40000.0 -40000.0 ? > x 70000.0 70000.0 x ) 0 }

@ __octahedral ( Slice u ) o i stride → v {
    : i n / ( slice_len [u] o ) stride
    : b wide == stride 8
    : f top ? wide 32767.0 127.0
    : ~ i k 0
    ~ < k n {
        : i at * k stride
        : f one # f ? wide ( __s16 o + at 4 ) ( __s8 o + at 2 )
        : ~ f x / # f ? wide ( __s16 o at ) ( __s8 o at ) one
        : ~ f y / # f ? wide ( __s16 o + at 2 ) ( __s8 o + at 1 ) one
        : f z - - 1.0 ( float_abs x ) ( float_abs y )
        : f t ? < z 0.0 - 0.0 z 0.0
        = x ? >= x 0.0 - x t + x t
        = y ? >= y 0.0 - y t + y t
        : f h / top ( float_sqrt + + * x x * y y * z z )
        ? wide {
            ( slice_put_u16_le o at & ( __near * x h ) 65535 ) ( slice_put_u16_le o + at 2 & ( __near * y h ) 65535 ) ( slice_put_u16_le o + at 4 & ( __near * z h ) 65535 )
        } {
            ( slice_put [u] o at # u & ( __near * x h ) 255 ) ( slice_put [u] o + at 1 # u & ( __near * y h ) 255 ) ( slice_put [u] o + at 2 # u & ( __near * z h ) 255 )
        }
        = k + k 1
    }
}

@ __quaternion ( Slice u ) o → v {
    : i n / ( slice_len [u] o ) 8
    : ~ i k 0
    ~ < k n {
        : i at * 8 k
        : i iw ( __s16 o + at 6 )
        : i big & iw 3
        : f sc / 0.7071067811865476 # f | iw 3
        : f x * sc # f ( __s16 o at )
        : f y * sc # f ( __s16 o + at 2 )
        : f z * sc # f ( __s16 o + at 4 )
        : f r - - - 1.0 * x x * y y * z z
        : f w ( float_sqrt ? > r 0.0 r 0.0 )
        ( slice_put_u16_le o + at * 2 & + big 1 3 & ( __near * x 32767.0 ) 65535 )
        ( slice_put_u16_le o + at * 2 & + big 2 3 & ( __near * y 32767.0 ) 65535 )
        ( slice_put_u16_le o + at * 2 & + big 3 3 & ( __near * z 32767.0 ) 65535 )
        ( slice_put_u16_le o + at * 2 big & ( __near * w 32767.0 ) 65535 )
        = k + k 1
    }
}

// 24 bits of a number and 8 of a power of two, each signed.
@ __exponential ( Slice u ) o → v {
    : i n / ( slice_len [u] o ) 4
    : ~ i k 0
    ~ < k n {
        : i v ( slice_u32_le o * 4 k )
        : i ex - >> v 24 * 2 & >> v 24 128
        : i m - & v 16777215 * 2 & v 8388608
        : f p ( bits_to_f64 << + 1023 ex 52 )
        ( slice_put_u32_le o * 4 k ( f32_to_bits # f32 * # f m p ) )
        = k + k 1
    }
}

@ __colour ( Slice u ) o i stride → v {
    : i n / ( slice_len [u] o ) stride
    : b wide == stride 8
    : f top ? wide 65535.0 255.0
    : ~ i k 0
    ~ < k n {
        : i at * k stride
        : i y ? wide ( slice_u16_le o at ) ( slice_byte o at )
        : i co ? wide ( __s16 o + at 2 ) ( __s8 o + at 1 )
        : i cg ? wide ( __s16 o + at 4 ) ( __s8 o + at 2 )
        : i al ? wide ( slice_u16_le o + at 6 ) ( slice_byte o + at 3 )
        : i full ? == al 0 0 - << 1 - 64 # i ( nurl_clz # u64 al ) 1
        : i a0 & al >> full 1
        : i a1 | << a0 1 & a0 1
        : f sc ? == full 0 0.0 / top # f full
        : i r ( __near * sc # f - + y co cg )
        : i g ( __near * sc # f + y cg )
        : i b2 ( __near * sc # f - - y co cg )
        : i a ( __near * sc # f a1 )
        ? wide {
            ( slice_put_u16_le o at & r 65535 ) ( slice_put_u16_le o + at 2 & g 65535 ) ( slice_put_u16_le o + at 4 & b2 65535 ) ( slice_put_u16_le o + at 6 & a 65535 )
        } {
            ( slice_put [u] o at # u & r 255 ) ( slice_put [u] o + at 1 # u & g 255 ) ( slice_put [u] o + at 2 # u & b2 255 ) ( slice_put [u] o + at 3 # u & a 255 )
        }
        = k + k 1
    }
}
