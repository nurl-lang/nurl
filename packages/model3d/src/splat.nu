// model3d/splat.nu — 3-D Gaussian splats: the .splat file, and writing both it
// and the PLY of a trained scene.
//
//   ( splat_read bytes )         → ! Scene String         .splat, 32 bytes each
//   ( splat_write scene )        → ! ( Vec u ) String     .splat
//   ( splat_write_ply scene )    → ! ( Vec u ) String     f_dc, f_rest, …
//
// The coefficients of `Splats.sh` are of the basis that training uses: function
// 0 is SH_C0, and 1, 2, 3 are -√(3/4π) y, √(3/4π) z, -√(3/4π) x. Its colours are
// sRGB, 0.5 + SH_C0 · coefficient for what does not change with direction.
//
// A .splat has no more than that one coefficient. Nodes that show splats are
// written into one list, moved to where they stand; a node that stretches
// unevenly stretches them by the middle of its three sizes.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`

: f SH_C0 0.28209479177387814

// Half a turn about x: from y down to y up.
@ _upright → Quat { ^ @ Quat { 1.0 0.0 0.0 0.0 } }

@ _splat_scene Splats s → Scene {
    : ~ Scene sc ( scene_new `` )
    // bounded: the splats once more
    : i k ( scene_splats sc ( mem_dup s ) )
    : ~ SceneNode n ( scene_node_new `splats` -1 ( splats_at k ) )
    = . n r ( _upright )
    : i _n ( scene_node sc n )
    ^ sc
}

// Turn k of the list, made a unit quaternion.
@ _unit_turn ( Slice f32 ) rot i k → v {
    : Quat q ( quat_unit @ Quat { # f ( slice_at [f32] rot * 4 k ) # f ( slice_at [f32] rot + * 4 k 1 ) # f ( slice_at [f32] rot + * 4 k 2 ) # f ( slice_at [f32] rot + * 4 k 3 ) } )
    ( slice_put [f32] rot * 4 k # f32 . q x ) ( slice_put [f32] rot + * 4 k 1 # f32 . q y ) ( slice_put [f32] rot + * 4 k 2 # f32 . q z ) ( slice_put [f32] rot + * 4 k 3 # f32 . q w )
}

@ splat_read ( Slice u ) b → !Scene String {
    : i len ( slice_len [u] b )
    ? | == len 0 != 0 % len 32 { ^ @ !Scene String { F ( model_error `splat` `its length is no multiple of 32` ) } } {}
    : i n / len 32
    // bounded: n is the file's length over 32
    : ~ Splats s @ Splats { ( string_new ) 0 ( vec_with_cap [f32] * 3 n ) ( vec_with_cap [f32] * 3 n ) ( vec_zeroed [f32] * 4 n ) ( vec_with_cap [f32] n ) ( vec_with_cap [f32] * 3 n ) }
    : ( Slice f32 ) rot ( slice_from_vec [f32] . s rot )
    : ~ i k 0
    ~ < k n {
        : ( Slice u ) w ( slice_window [u] b * 32 k 32 )
        : ~ i c 0
        ~ < c 3 {
            : f32 p ( bits_to_f32 ( slice_u32_le w * 4 c ) )
            : f32 z ( bits_to_f32 ( slice_u32_le w + 12 * 4 c ) )
            ? == 0.0 * 0.0 + # f p # f z {} { ^ @ !Scene String { F ( model_error `splat` `a number that is not finite` ) } }
            ( vec_push [f32] . s pos p )
            ( vec_push [f32] . s size z )
            ( vec_push [f32] . s sh # f32 / - / # f ( slice_byte w + 24 c ) 255.0 0.5 SH_C0 )
            = c + c 1
        }
        ( vec_push [f32] . s alpha # f32 / # f ( slice_byte w 27 ) 255.0 )
        = c 0
        ~ < c 4 { ( slice_put [f32] rot + * 4 k ? == c 0 3 - c 1 # f32 / # f - ( slice_byte w + 28 c ) 128 128.0 ) = c + c 1 }
        ( _unit_turn rot k )
        = k + k 1
    }
    ^ @ !Scene String { T ( _splat_scene s ) }
}

// ── turning what depends on direction ──

// The 2 l + 1 functions of band l towards the unit vector d.
@ __band i l V3 d → ( Vec f ) {
    : ( Vec f ) o ( vec_new [f] )
    : f x . d x
    : f y . d y
    : f z . d z
    ? == l 1 {
        ( vec_push [f] o * -0.4886025119029199 y ) ( vec_push [f] o * 0.4886025119029199 z ) ( vec_push [f] o * -0.4886025119029199 x )
    } {}
    ? == l 2 {
        ( vec_push [f] o * 1.0925484305920792 * x y )
        ( vec_push [f] o * -1.0925484305920792 * y z )
        ( vec_push [f] o * 0.31539156525252005 - - * 2.0 * z z * x x * y y )
        ( vec_push [f] o * -1.0925484305920792 * x z )
        ( vec_push [f] o * 0.5462742152960396 - * x x * y y )
    } {}
    ? == l 3 {
        ( vec_push [f] o * -0.5900435899266435 * y - * 3.0 * x x * y y )
        ( vec_push [f] o * 2.890611442640554 * * x y z )
        ( vec_push [f] o * -0.4570457994644658 * y - - * 4.0 * z z * x x * y y )
        ( vec_push [f] o * 0.3731763325901154 * z - - * 2.0 * z z * 3.0 * x x * 3.0 * y y )
        ( vec_push [f] o * -0.4570457994644658 * x - - * 4.0 * z z * x x * y y )
        ( vec_push [f] o * 1.445305721320277 * z - * x x * y y )
        ( vec_push [f] o * -0.5900435899266435 * x - * x x * 3.0 * y y )
    } {}
    ? == l 4 {
        : f z7 * 7.0 * z z
        ( vec_push [f] o * 2.5033429417967046 * * x y - * x x * y y )
        ( vec_push [f] o * -1.7701307697799304 * * y z - * 3.0 * x x * y y )
        ( vec_push [f] o * 0.9461746957575601 * * x y - z7 1.0 )
        ( vec_push [f] o * -0.6690465435572892 * * y z - z7 3.0 )
        ( vec_push [f] o * 0.10578554691520431 + 3.0 * * z z - * 5.0 z7 30.0 )
        ( vec_push [f] o * -0.6690465435572892 * * x z - z7 3.0 )
        ( vec_push [f] o * 0.47308734787878004 * - * x x * y y - z7 1.0 )
        ( vec_push [f] o * -1.7701307697799304 * * x z - * x x * 3.0 * y y )
        ( vec_push [f] o * 0.6258357354491761 - * * x x - * x x * 3.0 * y y * * y y - * 3.0 * x x * y y )
    } {}
    ^ o
}

// The matrix (rows after one another) that turns the coefficients of band l as
// q turns the splat: what the functions are at a few directions, before and
// after, solved for it.
@ __turn_band i l Quat q → ( Vec f ) {
    : i n + * 2 l 1
    // [ A | B ]: A x = B, by elimination
    // bounded: n is 9 at most: a band of the harmonics
    : ( Vec f ) m ( vec_zeroed [f] * * 2 n n )
    : ~ i r 0
    ~ < r n {
        // points spread over the ball
        : f z - 1.0 / * 2.0 + # f r 0.37 # f n
        : f a * 2.399963229728653 + # f r 0.61
        : f s ( float_sqrt ( f_max 0.0 - 1.0 * z z ) )
        : V3 d @ V3 { * s ( float_cos a ) * s ( float_sin a ) z }
        : ( Vec f ) here ( __band l d )
        : ( Vec f ) there ( __band l ( quat_rotate ( quat_conj q ) d ) )
        : ~ i c 0
        ~ < c n {
            ( vec_put [f] m + * * 2 n r c ( vec_at [f] here c ) )
            ( vec_put [f] m + + * * 2 n r n c ( vec_at [f] there c ) )
            = c + c 1
        }
        = r + r 1
    }
    : ~ i p 0
    ~ < p n {
        : ~ i best p
        = r p
        ~ < r n { ? > ( float_abs ( vec_at [f] m + * * 2 n r p ) ) ( float_abs ( vec_at [f] m + * * 2 n best p ) ) { = best r } {} = r + r 1 }
        : ~ i c 0
        ~ < c * 2 n {
            : f a ( vec_at [f] m + * * 2 n p c )
            ( vec_put [f] m + * * 2 n p c ( vec_at [f] m + * * 2 n best c ) )
            ( vec_put [f] m + * * 2 n best c a )
            = c + c 1
        }
        : f k / 1.0 ( vec_at [f] m + * * 2 n p p )
        = c 0
        ~ < c * 2 n { ( vec_put [f] m + * * 2 n p c * k ( vec_at [f] m + * * 2 n p c ) ) = c + c 1 }
        = r 0
        ~ < r n {
            ? != r p {
                : f w ( vec_at [f] m + * * 2 n r p )
                = c 0
                ~ < c * 2 n { ( vec_put [f] m + * * 2 n r c - ( vec_at [f] m + * * 2 n r c ) * w ( vec_at [f] m + * * 2 n p c ) ) = c + c 1 }
            } {}
            = r + r 1
        }
        = p + p 1
    }
    // bounded: n is 9 at most: a band of the harmonics
    : ( Vec f ) out ( vec_with_cap [f] * n n )
    = r 0
    ~ < r n {
        : ~ i c 0
        ~ < c n { ( vec_push [f] out ( vec_at [f] m + + * * 2 n r n c ) ) = c + c 1 }
        = r + r 1
    }
    ^ out
}

// Splats moved by m, in place.
@ _splats_move inout Splats s Aff m → v {
    : Trs t ( aff_split m )
    : f k ( float_cbrt ( float_abs * . . t s x * . . t s y . . t s z ) )
    : i n ( splats_count s )
    : i per * + . s degree 1 + . s degree 1
    : ~ ( Vec ( Vec f ) ) bands ( vec_new [( Vec f )] )
    : ~ i l 1
    ~ <= l . s degree { ( vec_push [( Vec f )] bands ( __turn_band l . t r ) ) = l + l 1 }
    : ( Slice f32 ) sh ( slice_from_vec [f32] . s sh )
    // bounded: 9
    : ( Vec f ) tmp ( vec_zeroed [f] 9 )
    : ~ i j 0
    ~ < j n {
        ( put3 . s pos j ( aff_point m ( at3 . s pos j ) ) )
        ( put3 . s size j ( v3_scale ( at3 . s size j ) k ) )
        : Quat q ( quat_mul . t r @ Quat { # f ( vec_at [f32] . s rot * 4 j ) # f ( vec_at [f32] . s rot + * 4 j 1 ) # f ( vec_at [f32] . s rot + * 4 j 2 ) # f ( vec_at [f32] . s rot + * 4 j 3 ) } )
        ( vec_put [f32] . s rot * 4 j # f32 . q x ) ( vec_put [f32] . s rot + * 4 j 1 # f32 . q y ) ( vec_put [f32] . s rot + * 4 j 2 # f32 . q z ) ( vec_put [f32] . s rot + * 4 j 3 # f32 . q w )
        = l 1
        ~ <= l . s degree {
            : i w + * 2 l 1
            : ( Slice f ) b2 ( slice_from_vec [f] ( vec_at [( Vec f )] bands - l 1 ) )
            : ~ i c 0
            ~ < c 3 {
                : i at + * 3 + * per j * l l c
                : ~ i r 0
                ~ < r w {
                    : ~ f sum 0.0
                    : ~ i q2 0
                    ~ < q2 w { = sum + sum * ( slice_at [f] b2 + * r w q2 ) # f ( slice_at [f32] sh + at * 3 q2 ) = q2 + q2 1 }
                    ( vec_put [f] tmp r sum )
                    = r + r 1
                }
                = r 0
                ~ < r w { ( slice_put [f32] sh + at * 3 r # f32 ( vec_at [f] tmp r ) ) = r + r 1 }
                = c + c 1
            }
            = l + l 1
        }
        = j + j 1
    }
}

// Every splat to be seen, in the frame of the files, in one list; __problem has
// found none.
@ __gathered Scene sc → ( Vec Splats ) {
    : ~ ( Vec Splats ) out ( vec_new [Splats] )
    : Pose pose ( pose_at sc -1 0.0 )
    : Aff down ( aff_trs ( v3_zero ) ( quat_conj ( _upright ) ) ( v3_all 1.0 ) )
    : ~ i k 0
    ~ n . sc nodes {
        ? & >= . n splats 0 ! ( vec_at [b] . pose hidden k ) {
            // bounded: splats of a scene, to write them
            : ~ Splats s ( mem_dup ( vec_at [Splats] . sc splats . n splats ) )
            : Aff m ( aff_mul down ( vec_at [Aff] . pose world k ) )
            : Aff o ( aff_one )
            : f off + + + ( v3_dist . m x . o x ) ( v3_dist . m y . o y ) ( v3_dist . m z . o z ) ( v3_len . m t )
            ? > off 1.0e-12 { ( _splats_move s m ) } {}
            ( vec_push [Splats] out s )
        } {}
        = k + k 1
    }
    ^ out
}

@ __whole Splats s → b {
    : i n ( splats_count s )
    : i per * + . s degree 1 + . s degree 1
    ^ & & & == ( vec_len [f32] . s size ) * 3 n == ( vec_len [f32] . s rot ) * 4 n == ( vec_len [f32] . s alpha ) n == ( vec_len [f32] . s sh ) * * 3 per n
}

// Why no splats of the scene can be written.
@ __problem Scene sc → String {
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ wrong } {}
    : Pose pose ( pose_at sc -1 0.0 )
    : ~ b any F
    : ~ i k 0
    ~ n . sc nodes {
        ? & >= . n splats 0 ! ( vec_at [b] . pose hidden k ) {
            : Splats s0 ( vec_at [Splats] . sc splats . n splats )
            ? | < . s0 degree 0 > . s0 degree 4 { ^ ( string_from `splats of a degree past 4` ) } {}
            ? ( __whole s0 ) {} { ^ ( string_from `splats without all of their numbers` ) }
            = any T
        } {}
        = k + k 1
    }
    ^ ( string_from ? any `` `the scene has no splats` )
}

@ splat_write_ply Scene sc → !( Vec u ) String {
    : String why ( __problem sc )
    ? > ( string_len why ) 0 { ^ @ !( Vec u ) String { F ( model_error `PLY` ( string_data why ) ) } } {}
    : ( Vec Splats ) all ( __gathered sc )
    : ~ i n 0
    : ~ i degree 0
    ~ s0 all { = n + n ( splats_count s0 ) ? > . s0 degree degree { = degree . s0 degree } {} }
    : i per * + degree 1 + degree 1
    : ~ String o ( string_from `ply\nformat binary_little_endian 1.0\nelement vertex ` )
    ( string_push_int o n )
    ( string_push_str o `\nproperty float x\nproperty float y\nproperty float z\nproperty float nx\nproperty float ny\nproperty float nz\n` )
    ( __names o `f_dc_` 3 ) ( __names o `f_rest_` * 3 - per 1 )
    ( string_push_str o `property float opacity\n` )
    ( __names o `scale_` 3 ) ( __names o `rot_` 4 )
    ( string_push_str o `end_header\n` )
    // bounded: the head of what is written
    : ( Vec u ) out ( slice_to_vec [u] ( string_bytes o ) )
    // bounded: what is written
    ( vec_reserve [u] out * n * 4 + 14 * 3 per )
    ~ s0 all {
        : i own * + . s0 degree 1 + . s0 degree 1
        : ~ i k 0
        ~ < k ( splats_count s0 ) {
            : ~ i c 0
            ~ < c 3 { ( __f32 out ( vec_at [f32] . s0 pos + * 3 k c ) ) = c + c 1 }
            ( __f32 out # f32 0.0 ) ( __f32 out # f32 0.0 ) ( __f32 out # f32 0.0 )
            : i at * * 3 own k
            = c 0
            ~ < c 3 { ( __f32 out ( vec_at [f32] . s0 sh + at c ) ) = c + c 1 }
            = c 0
            ~ < c 3 {
                : ~ i j 1
                ~ < j per { ( __f32 out ? < j own ( vec_at [f32] . s0 sh + + at * 3 j c ) # f32 0.0 ) = j + j 1 }
                = c + c 1
            }
            : f a ( f_clamp # f ( vec_at [f32] . s0 alpha k ) 1.0e-9 0.99999994 )
            ( __f32 out # f32 ( float_log / a - 1.0 a ) )
            = c 0
            ~ < c 3 { ( __f32 out # f32 ( float_log ( f_max 1.0e-30 # f ( vec_at [f32] . s0 size + * 3 k c ) ) ) ) = c + c 1 }
            ( __f32 out ( vec_at [f32] . s0 rot + * 4 k 3 ) )
            = c 0
            ~ < c 3 { ( __f32 out ( vec_at [f32] . s0 rot + * 4 k c ) ) = c + c 1 }
            = k + k 1
        }
    }
    ^ @ !( Vec u ) String { T out }
}

@ __names String o s name i n → v {
    : ~ i k 0
    ~ < k n { ( string_push_str o `property float ` ) ( string_push_str o name ) ( string_push_int o k ) ( string_push_char o 10 ) = k + k 1 }
}

inline @ __f32 ( Vec u ) out f32 x → v { ( vec_push_word_u8 out ( f32_to_bits x ) 4 F ) }

@ __byte f x → u { ^ # u ? == x x # i ( float_round ( f_clamp x 0.0 255.0 ) ) 0 }

@ splat_write Scene sc → !( Vec u ) String {
    : String why ( __problem sc )
    ? > ( string_len why ) 0 { ^ @ !( Vec u ) String { F ( model_error `splat` ( string_data why ) ) } } {}
    : ( Vec Splats ) all ( __gathered sc )
    : ( Vec u ) out ( vec_new [u] )
    ~ s0 all {
        : i per * + . s0 degree 1 + . s0 degree 1
        : ~ i k 0
        ~ < k ( splats_count s0 ) {
            : ~ i c 0
            ~ < c 3 { ( __f32 out ( vec_at [f32] . s0 pos + * 3 k c ) ) = c + c 1 }
            = c 0
            ~ < c 3 { ( __f32 out ( vec_at [f32] . s0 size + * 3 k c ) ) = c + c 1 }
            = c 0
            ~ < c 3 { ( vec_push [u] out ( __byte * 255.0 + 0.5 * SH_C0 # f ( vec_at [f32] . s0 sh + * * 3 per k c ) ) ) = c + c 1 }
            ( vec_push [u] out ( __byte * 255.0 # f ( vec_at [f32] . s0 alpha k ) ) )
            ( vec_push [u] out ( __byte + 128.0 * 128.0 # f ( vec_at [f32] . s0 rot + * 4 k 3 ) ) )
            = c 0
            ~ < c 3 { ( vec_push [u] out ( __byte + 128.0 * 128.0 # f ( vec_at [f32] . s0 rot + * 4 k c ) ) ) = c + c 1 }
            = k + k 1
        }
    }
    ^ @ !( Vec u ) String { T out }
}
