// bvh/wide.nu — a tree of up to eight children a node, in 80 bytes a node, as
// graphics cards walk it (Ylitie, Karras and Laine 2017).
//
//   : Bvh8 w ( bvh8_from ( bvh2_build b 3 12 ) )
//
// `words` are 20 numbers of 32 bits a node, five groups of four, kept as the bits of an
// f32 (which is how a kernel loads them):
//
//   0  where the grid starts (x y z, f32), and four bytes: the exponents of the
//      grid's steps in x, y, z (signed), then a bit for each child that is a node
//   1  the first child node, the first entry (into `order`), a byte for each child:
//      0 none; a node: 0x20 | 24 + its place; a leaf: 1, 3 or 7 for one, two or
//      three entries in the top three bits, and the first one's place from the
//      node's first entry below
//   2  lo x of eight children, a byte each, then lo y
//   3  lo z, then hi x
//   4  hi y, then hi z
//
// A child stands where a ray that goes through the node towards its octant comes
// by early: place `s` is the one furthest along (s & 4 ? + : -, s & 2 …, s & 1 …)
// reversed, so walking the places by `s ^ octant of the ray` goes front to back.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `build.nu`

: Bvh8 { ( Vec f32 ) words ( Vec i32 ) order }

@ bvh8_len Bvh8 t → i { ^ / ( vec_len [f32] . t words ) 20 }

@ __area2 ( Slice f32 ) bx i k → f {
    : f x - # f ( slice_at [f32] bx + * 6 k 3 ) # f ( slice_at [f32] bx * 6 k )
    : f y - # f ( slice_at [f32] bx + * 6 k 4 ) # f ( slice_at [f32] bx + * 6 k 1 )
    : f z - # f ( slice_at [f32] bx + * 6 k 5 ) # f ( slice_at [f32] bx + * 6 k 2 )
    ^ + * x y + * y z * z x
}

// The smallest e with 255 steps of 2^e over `ext`.
@ __step_exp f ext → i {
    ? > ext 0.0 {} { ^ -126 }
    : f q / ext 255.0
    : ~ i e - & >> ( f64_to_bits q ) 52 2047 1023
    ? < ( bits_to_f64 << + e 1023 52 ) q { = e + e 1 } {}
    ^ ? < e -126 -126 ? > e 127 127 e
}

// The tree's leaves hold at most three entries. A tree without boxes gives one
// node without children.
@ bvh8_from Bvh2 t → Bvh8 {
    : ( Slice f32 ) bx ( slice_from_vec [f32] . t box )
    : ( Slice i32 ) ta ( slice_from_vec [i32] . t a )
    : ( Slice i32 ) tn ( slice_from_vec [i32] . t n )
    : ( Vec f32 ) words ( vec_zeroed [f32] 20 )
    : ( Vec i32 ) order ( vec_with_cap [i32] ( vec_len [i32] . t order ) )
    ? == ( bvh2_len t ) 0 { ^ @ Bvh8 { words order } } {}
    : ( Vec i ) todo ( vec_new [i] )
    ( vec_push [i] todo 0 ) ( vec_push [i] todo 0 )
    : ( Vec i ) kids ( vec_zeroed [i] 8 )
    : ( Vec i ) place ( vec_zeroed [i] 8 )  // the child at each place, -1 none
    : ( Vec b ) used ( vec_zeroed [b] 8 )
    ~ > ( vec_len [i] todo ) 0 {
        : i top ( vec_len [i] todo )
        : i src ( vec_at [i] todo - top 1 )
        : i dst ( vec_at [i] todo - top 2 )
        : b _t ( vec_truncate [i] todo - top 2 )
        // the children: the largest node among them is opened until there are eight
        ( vec_put [i] kids 0 src )
        : ~ i n 1
        : ~ b more T
        ~ & more < n 8 {
            : ~ i best -1
            : ~ f area -1.0
            : ~ i k 0
            ~ < k n {
                : i c ( vec_at [i] kids k )
                ? == # i ( slice_at [i32] tn c ) 0 { : f a ( __area2 bx c ) ? > a area { = area a = best k } {} } {}
                = k + k 1
            }
            ? < best 0 { = more F } {
                : i c # i ( slice_at [i32] ta ( vec_at [i] kids best ) )
                ( vec_put [i] kids best c )
                ( vec_put [i] kids n + c 1 )
                = n + n 1
            }
        }
        ( __places bx src kids n place used )
        : f px # f ( slice_at [f32] bx * 6 src )
        : f py # f ( slice_at [f32] bx + * 6 src 1 )
        : f pz # f ( slice_at [f32] bx + * 6 src 2 )
        : i ex ( __step_exp - # f ( slice_at [f32] bx + * 6 src 3 ) px )
        : i ey ( __step_exp - # f ( slice_at [f32] bx + * 6 src 4 ) py )
        : i ez ( __step_exp - # f ( slice_at [f32] bx + * 6 src 5 ) pz )
        : i kid0 / ( vec_len [f32] words ) 20
        : i ent0 ( vec_len [i32] order )
        : ( Vec i ) w ( vec_zeroed [i] 20 )
        : ~ i imask 0
        : ~ i s 0
        ~ < s 8 {
            : i c ( vec_at [i] place s )
            ? >= c 0 {
                : i cn # i ( slice_at [i32] tn c )
                : i meta ? == cn 0 | 32 + 24 s | << - << 1 ? > cn 3 3 cn 1 5 - ( vec_len [i32] order ) ent0
                ? == cn 0 {
                    = imask | imask << 1 s
                    : i at / ( vec_len [f32] words ) 20
                    : ~ i z 0
                    ~ < z 20 { ( vec_push [f32] words # f32 0.0 ) = z + z 1 }
                    ( vec_push [i] todo at ) ( vec_push [i] todo c )
                } {
                    : ~ i j 0
                    ~ < j cn { ( vec_push [i32] order ( vec_at [i32] . t order + # i ( slice_at [i32] ta c ) j ) ) = j + j 1 }
                }
                ( __byte w 6 s meta )
                ( __byte w 8 s ( __lo_step # f ( slice_at [f32] bx * 6 c ) px ex ) )
                ( __byte w 10 s ( __lo_step # f ( slice_at [f32] bx + * 6 c 1 ) py ey ) )
                ( __byte w 12 s ( __lo_step # f ( slice_at [f32] bx + * 6 c 2 ) pz ez ) )
                ( __byte w 14 s ( __hi_step # f ( slice_at [f32] bx + * 6 c 3 ) px ex ) )
                ( __byte w 16 s ( __hi_step # f ( slice_at [f32] bx + * 6 c 4 ) py ey ) )
                ( __byte w 18 s ( __hi_step # f ( slice_at [f32] bx + * 6 c 5 ) pz ez ) )
            } {}
            = s + s 1
        }
        ( vec_put [i] w 0 ( f32_to_bits # f32 px ) )
        ( vec_put [i] w 1 ( f32_to_bits # f32 py ) )
        ( vec_put [i] w 2 ( f32_to_bits # f32 pz ) )
        ( vec_put [i] w 3 | | | & ex 255 << & ey 255 8 << & ez 255 16 << imask 24 )
        ( vec_put [i] w 4 kid0 )
        ( vec_put [i] w 5 ent0 )
        = s 0
        ~ < s 20 { ( vec_put [f32] words + * 20 dst s ( bits_to_f32 & ( vec_at [i] w s ) 4294967295 ) ) = s + s 1 }
    }
    ^ @ Bvh8 { words order }
}

// Byte s of the eight that start at word `at`.
@ __byte ( Vec i ) w i at i s i x → v {
    : i k + at / s 4
    ( vec_put [i] w k | ( vec_at [i] w k ) << & x 255 * 8 & s 3 )
}

// Grid steps from `origin` to x, rounded away from the inside.
@ __lo_step f x f origin i e → i {
    : f q ( float_floor * - x origin ( bits_to_f64 << - 1023 e 52 ) )
    ^ ? < q 0.0 0 ? > q 255.0 255 # i q
}

@ __hi_step f x f origin i e → i {
    : f q ( float_ceil * - x origin ( bits_to_f64 << - 1023 e 52 ) )
    ^ ? < q 0.0 0 ? > q 255.0 255 # i q
}

// Each child to the free place whose octant it lies furthest towards, the pair
// that gains the most first.
@ __places ( Slice f32 ) bx i node ( Vec i ) kids i n ( Vec i ) place ( Vec b ) used → v {
    : ~ i s 0
    ~ < s 8 { ( vec_put [i] place s -1 ) ( vec_put [b] used s F ) = s + s 1 }
    : f mx + # f ( slice_at [f32] bx * 6 node ) # f ( slice_at [f32] bx + * 6 node 3 )
    : f my + # f ( slice_at [f32] bx + * 6 node 1 ) # f ( slice_at [f32] bx + * 6 node 4 )
    : f mz + # f ( slice_at [f32] bx + * 6 node 2 ) # f ( slice_at [f32] bx + * 6 node 5 )
    : ~ i done 0
    ~ < done n {
        : ~ f best -1.0e300
        : ~ i bk 0
        : ~ i bs 0
        : ~ i k 0
        ~ < k n {
            ? ( vec_at [b] used k ) {} {
                : i c ( vec_at [i] kids k )
                : f x - + # f ( slice_at [f32] bx * 6 c ) # f ( slice_at [f32] bx + * 6 c 3 ) mx
                : f y - + # f ( slice_at [f32] bx + * 6 c 1 ) # f ( slice_at [f32] bx + * 6 c 4 ) my
                : f z - + # f ( slice_at [f32] bx + * 6 c 2 ) # f ( slice_at [f32] bx + * 6 c 5 ) mz
                = s 0
                ~ < s 8 {
                    ? < ( vec_at [i] place s ) 0 {
                        : f g + ? != & s 4 0 x - 0.0 x + ? != & s 2 0 y - 0.0 y ? != & s 1 0 z - 0.0 z
                        ? > g best { = best g = bk k = bs s } {}
                    } {}
                    = s + s 1
                }
            }
            = k + k 1
        }
        ( vec_put [i] place bs ( vec_at [i] kids bk ) )
        ( vec_put [b] used bk T )
        = done + done 1
    }
}
