// pathtrace/bake.nu — a scene as the tables the kernel reads.
//
// What does not change with time (trees of meshes, triangles, materials,
// textures) is made once; what does (where things are, lights that move, meshes
// that bend) is made for every moment.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/bytes.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/bvh/src/bvh.nu`

@ put4 ( Vec f32 ) v f a f b f c f d → v {
    ( vec_push [f32] v # f32 a ) ( vec_push [f32] v # f32 b ) ( vec_push [f32] v # f32 c ) ( vec_push [f32] v # f32 d )
}

@ put3w ( Vec f32 ) v V3 a f d → v { ( put4 v . a x . a y . a z d ) }

@ put_bits ( Vec f32 ) v i x → v { ( vec_push [f32] v ( bits_to_f32 & x 4294967295 ) ) }

// A unit vector in 32 bits: the octahedron unfolded, 16 bits a side.
@ oct_pack V3 n → i {
    : f s + + ( float_abs . n x ) ( float_abs . n y ) ( float_abs . n z )
    ? > s 0.0 {} { ^ 2147516415 }
    : ~ f x / . n x s
    : ~ f y / . n y s
    ? < . n z 0.0 {
        : f ox x
        = x * - 1.0 ( float_abs y ) ? < ox 0.0 -1.0 1.0
        = y * - 1.0 ( float_abs ox ) ? < y 0.0 -1.0 1.0
    } {}
    : i a # i ( float_round * 65535.0 ( f_clamp + 0.5 * 0.5 x 0.0 1.0 ) )
    : i b # i ( float_round * 65535.0 ( f_clamp + 0.5 * 0.5 y 0.0 1.0 ) )
    ^ | a << b 16
}

@ rgba_pack f r f g f b f a → i {
    : i x # i ( float_round * 255.0 ( f_clamp r 0.0 1.0 ) )
    : i y # i ( float_round * 255.0 ( f_clamp g 0.0 1.0 ) )
    : i z # i ( float_round * 255.0 ( f_clamp b 0.0 1.0 ) )
    : i w # i ( float_round * 255.0 ( f_clamp a 0.0 1.0 ) )
    ^ | | | x << y 8 << z 16 << w 24
}

// ── triangles ──

// Trees and triangles of many parts, one behind the other. `tri` has 12 numbers
// a triangle (bvh/kernel.nu), `attr` 16:
//   three packed normals, the material; uv of corners 0 and 1; uv of corner 2, the
//   packed tangent, its side; three packed colours, the number among the part's
//   shining triangles (-1: it does not shine)
: Geo { ( Vec f32 ) nodes ( Vec f32 ) tri ( Vec f32 ) attr }

@ geo_new → Geo { ^ @ Geo { ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) } }

// Where a mesh lies in them, its box, and its shining triangles: 12 numbers each,
// the corner and two sides in the mesh's own frame, then the radiance and 0.
: Built { i node0 i tri0 i ntri Box3 box ( Vec f32 ) shine }

@ __uv ( Vec f32 ) uv i k i c → f { ^ ? < + * 2 k c ( vec_len [f32] uv ) # f ( vec_at [f32] uv + * 2 k c ) 0.0 }

@ __shines Material m → b { ^ & > + + . . m emit x . . m emit y . . m emit z 0.0 < . . m emit_tex tex 0 }

@ __rgba_of ( Vec f32 ) col i v → i {
    ? <= ( vec_len [f32] col ) + * 4 v 3 { ^ 4294967295 } {}
    ^ ( rgba_pack # f ( vec_at [f32] col * 4 v ) # f ( vec_at [f32] col + * 4 v 1 ) # f ( vec_at [f32] col + * 4 v 2 ) # f ( vec_at [f32] col + * 4 v 3 ) )
}

// All parts of a mesh as one tree. A part without normals is flat.
@ geo_add inout Geo g ( Vec Part ) parts ( Vec Material ) mats i threads → Built {
    : ~ i total 0
    ~ p parts { = total + total ( part_triangles p ) }
    : ~ Boxes bx ( boxes_new total )
    : ( Vec i ) from ( vec_new [i] )
    : ~ Box3 whole ( box3_none )
    ~ p parts {
        ( vec_push [i] from ( boxes_len bx ) )
        : i nt ( part_triangles p )
        : ( Slice f32 ) ps ( slice_from_vec [f32] . p pos )
        : ( Slice u32 ) ix ( slice_from_vec [u32] . p idx )
        : ~ i t 0
        ~ < t nt {
            : V3 a ( __corner ps ix * 3 t )
            : V3 b ( __corner ps ix + * 3 t 1 )
            : V3 c ( __corner ps ix + * 3 t 2 )
            : V3 lo ( v3_min a ( v3_min b c ) )
            : V3 hi ( v3_max a ( v3_max b c ) )
            ( boxes_push bx lo hi )
            = whole @ Box3 { ( v3_min . whole lo lo ) ( v3_max . whole hi hi ) }
            = t + t 1
        }
    }
    : Bvh8 tree ( bvh8_from ( bvh2_build bx 3 threads ) )
    : i node0 / ( vec_len [f32] . g nodes ) 20
    : i tri0 / ( vec_len [f32] . g tri ) 12
    ( vec_extend [f32] . g nodes . tree words )
    ( vec_reserve [f32] . g tri + ( vec_len [f32] . g tri ) * 12 total )
    ( vec_reserve [f32] . g attr + ( vec_len [f32] . g attr ) * 16 total )
    : ( Vec f32 ) shine ( vec_new [f32] )
    ~ e32 . tree order {
        : i e # i e32
        : ~ i k - ( vec_len [i] from ) 1
        ~ > ( vec_at [i] from k ) e { = k - k 1 }
        ( __triangle g ( vec_at [Part] parts k ) - e ( vec_at [i] from k ) mats shine )
    }
    ^ @ Built { node0 tri0 total whole shine }
}

@ __corner ( Slice f32 ) ps ( Slice u32 ) ix i at → V3 {
    : ( Slice f32 ) w ( slice_window [f32] ps * 3 # i ( slice_at [u32] ix at ) 3 )
    ^ @ V3 { # f ( slice_at [f32] w 0 ) # f ( slice_at [f32] w 1 ) # f ( slice_at [f32] w 2 ) }
}

@ __triangle inout Geo g Part p i t ( Vec Material ) mats ( Vec f32 ) shine → v {
    : i ia # i ( vec_at [u32] . p idx * 3 t )
    : i ib # i ( vec_at [u32] . p idx + * 3 t 1 )
    : i ic # i ( vec_at [u32] . p idx + * 3 t 2 )
    : V3 a ( at3 . p pos ia )
    : V3 e1 ( v3_sub ( at3 . p pos ib ) a )
    : V3 e2 ( v3_sub ( at3 . p pos ic ) a )
    ( put3w . g tri a 0.0 ) ( put3w . g tri e1 0.0 ) ( put3w . g tri e2 0.0 )
    : i n ( part_vertices p )
    ? == ( vec_len [f32] . p nrm ) * 3 n {
        ( put_bits . g attr ( oct_pack ( at3 . p nrm ia ) ) ) ( put_bits . g attr ( oct_pack ( at3 . p nrm ib ) ) ) ( put_bits . g attr ( oct_pack ( at3 . p nrm ic ) ) )
    } {
        : i fn ( oct_pack ( v3_unit ( v3_cross e1 e2 ) ) )
        ( put_bits . g attr fn ) ( put_bits . g attr fn ) ( put_bits . g attr fn )
    }
    : i mk ? < . p material 0 0 + . p material 1
    ( put_bits . g attr mk )
    : b second ?? ( vec_get [Material] mats . p material ) { T m → & == . . m base_tex set 1 > ( vec_len [f32] . p uv1 ) 0 F → F }
    : ( Vec f32 ) uv ? second . p uv1 . p uv
    ( put4 . g attr ( __uv uv ia 0 ) ( __uv uv ia 1 ) ( __uv uv ib 0 ) ( __uv uv ib 1 ) )
    ( vec_push [f32] . g attr # f32 ( __uv uv ic 0 ) ) ( vec_push [f32] . g attr # f32 ( __uv uv ic 1 ) )
    ? == ( vec_len [f32] . p tan ) * 4 n {
        : V3 tv @ V3 { # f ( vec_at [f32] . p tan * 4 ia ) # f ( vec_at [f32] . p tan + * 4 ia 1 ) # f ( vec_at [f32] . p tan + * 4 ia 2 ) }
        ( put_bits . g attr ( oct_pack tv ) )
        ( vec_push [f32] . g attr ( vec_at [f32] . p tan + * 4 ia 3 ) )
    } {
        // the way u grows on this triangle
        : f u1 - ( __uv uv ib 0 ) ( __uv uv ia 0 )
        : f v1 - ( __uv uv ib 1 ) ( __uv uv ia 1 )
        : f u2 - ( __uv uv ic 0 ) ( __uv uv ia 0 )
        : f v2 - ( __uv uv ic 1 ) ( __uv uv ia 1 )
        : f d - * u1 v2 * u2 v1
        : V3 tv ( v3_unit_or ( v3_scale ( v3_sub ( v3_scale e1 v2 ) ( v3_scale e2 v1 ) ) ? < d 0.0 -1.0 1.0 ) ( v3_unit_or e1 @ V3 { 1.0 0.0 0.0 } ) )
        ( put_bits . g attr ( oct_pack tv ) )
        ( vec_push [f32] . g attr # f32 ? < d 0.0 1.0 -1.0 )
    }
    ( put_bits . g attr ( __rgba_of . p col ia ) ) ( put_bits . g attr ( __rgba_of . p col ib ) ) ( put_bits . g attr ( __rgba_of . p col ic ) )
    : ~ i ls -1
    ?? ( vec_get [Material] mats . p material ) {
        T m → {
            ? ( __shines m ) {
                = ls / ( vec_len [f32] shine ) 12
                ( put3w shine a 0.0 ) ( put3w shine e1 0.0 )
                ( vec_push [f32] shine # f32 . e2 x ) ( vec_push [f32] shine # f32 . e2 y ) ( vec_push [f32] shine # f32 . e2 z )
                ( put_bits shine . p material )
            } {}
        }
        F → {}
    }
    ( put_bits . g attr ls )
}

// ── materials and textures ──

: i MAT_WORDS 72

: i MF_THIN 1

: i MF_TWO 2

: i MF_UNLIT 4

: i MF_MASK 8

: i MF_BLEND 16

: i MF_SPLAT 32

@ __tex_words ( Vec f32 ) v TexRef r → v {
    ( put_bits v ? < . r tex 0 0 + . r tex 1 )
    ( vec_push [f32] v # f32 . r su ) ( vec_push [f32] v # f32 . r sv ) ( vec_push [f32] v # f32 . r rot )
    ( put4 v . r ou . r ov 0.0 0.0 )
}

@ __mat_words ( Vec f32 ) v Material m → v {
    : i start ( vec_len [f32] v )
    : i mode ?? . m mode { Opaque → 0 Mask → MF_MASK Blend → MF_BLEND }
    : i flags | | | ? . m thin MF_THIN 0 ? . m two_sided MF_TWO 0 ? . m unlit MF_UNLIT 0 mode
    ( put3w v . m base . m metallic )
    ( put4 v . m rough . m alpha ( f_max 1.0001 . m ior ) . m transmit )
    ( put3w v . m emit . m through )
    ( put4 v . m coat . m coat_rough . m sheen_rough . m spec )
    ( put3w v . m sheen . m aniso )
    ( vec_push [f32] v # f32 . . m absorb x ) ( vec_push [f32] v # f32 . . m absorb y ) ( vec_push [f32] v # f32 . . m absorb z ) ( put_bits v flags )
    ( put3w v . m through_tint . m nrm_scale )
    ( put3w v . m spec_tint . m cutoff )
    ( __tex_words v . m base_tex ) ( __tex_words v . m mr_tex ) ( __tex_words v . m nrm_tex ) ( __tex_words v . m emit_tex ) ( __tex_words v . m transmit_tex )
    ~ < - ( vec_len [f32] v ) start MAT_WORDS { ( vec_push [f32] v # f32 0.0 ) }
}

// All materials; number 0 is what a part without one looks like.
@ bake_materials ( Vec Material ) mats → ( Vec f32 ) {
    : ( Vec f32 ) v ( vec_with_cap [f32] * MAT_WORDS + 1 ( vec_len [Material] mats ) )
    ( __mat_words v ( material_new `` ( v3_all 0.8 ) 0.0 0.9 ) )
    ~ m mats { ( __mat_words v m ) }
    ^ v
}

// Pictures as r g b a bytes one behind the other, and four numbers for each: where
// its pixels start (in pixels), width, height, and how it is read: bit 0 sRGB, bit 1
// nearest, bits 2-3 and 4-5 the wrap in u and v (0 repeat, 1 mirror, 2 clamp).
: Texels { ( Vec u ) px ( Vec f32 ) desc }

@ __wrap_bits Wrap w → i { ^ ?? w { Repeat → 0 Mirror → 1 Clamp → 2 } }

@ bake_textures ( Vec Texture ) ts → Texels {
    : ~ i bytes 16
    ~ t ts { = bytes + bytes * 4 * ( image_width . t img ) ( image_height . t img ) }
    : ( Vec u ) px ( vec_with_cap [u] bytes )
    : ( Vec f32 ) desc ( vec_new [f32] )
    ~ t ts {
        : i w ( image_width . t img )
        : i h ( image_height . t img )
        : i ch ( image_channels . t img )
        ( put_bits desc / ( vec_len [u] px ) 4 ) ( put_bits desc w ) ( put_bits desc h )
        ( put_bits desc | | | ? . t srgb 1 0 ? . t nearest 2 0 << ( __wrap_bits . t wrap_u ) 2 << ( __wrap_bits . t wrap_v ) 4 )
        : ( Slice u ) src ( slice_from_vec [u] . . t img data )
        : i n * w h
        ? & == ch 4 == ( slice_len [u] src ) * 4 n { ( bytes_extend_slice px src ) } {
            : ~ i k 0
            ~ < k n {
                : i a * k ch
                : u r ( slice_at [u] src a )
                ( vec_push [u] px r )
                ( vec_push [u] px ? >= ch 3 ( slice_at [u] src + a 1 ) r )
                ( vec_push [u] px ? >= ch 3 ( slice_at [u] src + a 2 ) r )
                ( vec_push [u] px ? == ch 4 ( slice_at [u] src + a 3 ) ? == ch 2 ( slice_at [u] src + a 1 ) # u 255 )
                = k + k 1
            }
        }
    }
    // (a scene without pictures: one, so that there is a buffer)
    ~ < ( vec_len [u] px ) 16 { ( vec_push [u] px # u 255 ) }
    ? == ( vec_len [f32] desc ) 0 { ( put_bits desc 0 ) ( put_bits desc 1 ) ( put_bits desc 1 ) ( put_bits desc 0 ) } {}
    ^ @ Texels { px desc }
}

// ── picking among many ──

// Walker's table: entry k is taken with probability w_k / Σ w by one uniform
// number for the entry and one for `keep` or `other`.
: Alias { ( Vec f32 ) keep ( Vec i32 ) other f sum }

@ alias_new ( Vec f ) w → Alias {
    : i n ( vec_len [f] w )
    : ~ f sum 0.0
    ~ x w { = sum + sum x }
    : ( Vec f32 ) keep ( vec_zeroed [f32] n )
    : ( Vec i32 ) other ( vec_zeroed [i32] n )
    ? > sum 0.0 {} { ^ @ Alias { keep other 0.0 } }
    : ( Vec f ) q ( vec_with_cap [f] n )
    : ( Vec i ) small ( vec_new [i] )
    : ( Vec i ) large ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        : f x / * ( vec_at [f] w k ) # f n sum
        ( vec_push [f] q x )
        ? < x 1.0 { ( vec_push [i] small k ) } { ( vec_push [i] large k ) }
        = k + k 1
    }
    ~ & > ( vec_len [i] small ) 0 > ( vec_len [i] large ) 0 {
        : i s ( vec_at [i] small - ( vec_len [i] small ) 1 )
        : i l ( vec_at [i] large - ( vec_len [i] large ) 1 )
        : ?i _p ( vec_pop [i] small )
        ( vec_put [f32] keep s # f32 ( vec_at [f] q s ) )
        ( vec_put [i32] other s # i32 l )
        : f r - + ( vec_at [f] q l ) ( vec_at [f] q s ) 1.0
        ( vec_put [f] q l r )
        ? < r 1.0 { : ?i _q ( vec_pop [i] large ) ( vec_push [i] small l ) } {}
    }
    ~ x large { ( vec_put [f32] keep x # f32 1.0 ) ( vec_put [i32] other x # i32 x ) }
    ~ x small { ( vec_put [f32] keep x # f32 1.0 ) ( vec_put [i32] other x # i32 x ) }
    ^ @ Alias { keep other sum }
}

// ── lights ──

// Kinds of a light's record, 16 numbers:
//   place or corner, kind; first side, probability of being picked; second side,
//   what the table keeps; radiance (intensity for a point), the table's other
: i LT_TRI 0

: i LT_QUAD 1

: i LT_POINT 2

: i LT_SPOT 3

: Lights { ( Vec f32 ) rec ( Vec f ) power i n V3 sun_dir V3 sun_power f sun_size }

@ lights_new → Lights { ^ @ Lights { ( vec_new [f32] ) ( vec_new [f] ) 0 ( v3 0.0 1.0 0.0 ) ( v3_zero ) 0.00465 } }

@ __light_rec inout Lights l i kind V3 at V3 a V3 b V3 power f weight → v {
    ( vec_push [f32] . l rec # f32 . at x ) ( vec_push [f32] . l rec # f32 . at y ) ( vec_push [f32] . l rec # f32 . at z ) ( put_bits . l rec kind )
    ( put3w . l rec a 0.0 ) ( put3w . l rec b 1.0 ) ( put3w . l rec power 0.0 )
    ( vec_push [f] . l power weight )
    = . l n + . l n 1
}

// The shining triangles of a mesh that stands at m; the first one's number.
@ lights_add_shine inout Lights l ( Vec f32 ) shine Aff m ( Vec Material ) mats → i {
    : i first . l n
    : i n / ( vec_len [f32] shine ) 12
    : ~ i k 0
    ~ < k n {
        : V3 at ( aff_point m ( at3 shine * 4 k ) )
        : V3 a ( aff_dir m @ V3 { # f ( vec_at [f32] shine + * 12 k 4 ) # f ( vec_at [f32] shine + * 12 k 5 ) # f ( vec_at [f32] shine + * 12 k 6 ) } )
        : V3 b ( aff_dir m @ V3 { # f ( vec_at [f32] shine + * 12 k 8 ) # f ( vec_at [f32] shine + * 12 k 9 ) # f ( vec_at [f32] shine + * 12 k 10 ) } )
        : i mk ( f32_to_bits ( vec_at [f32] shine + * 12 k 11 ) )
        : Material mt ( vec_at [Material] mats mk )
        : f area * 0.5 ( v3_len ( v3_cross a b ) )
        ( __light_rec l LT_TRI at a b . mt emit * area ( luminance . mt emit ) )
        = k + k 1
    }
    ^ first
}

@ lights_add inout Lights l Light x Aff m → v {
    : V3 dir ( v3_unit_or . m z @ V3 { 0.0 0.0 1.0 } )
    // (a lamp gives light: less than none, or no number, is none)
    : V3 p0 ( v3_scale . x color . x power )
    : V3 power ? ( v3_is_finite p0 ) ( v3_max p0 ( v3_zero ) ) ( v3_zero )
    ?? . x kind {
        Sun → {
            // (one sun: the brightest)
            ? > ( luminance power ) ( luminance . l sun_power ) {
                = . l sun_dir dir
                = . l sun_power power
                = . l sun_size ( f_max 0.0005 . x size )
            } {}
        }
        Point → { ( __light_rec l LT_POINT . m t @ V3 { . x size 0.0 0.0 } ( v3_zero ) power * 12.566370614359172 ( luminance power ) ) }
        Spot → { ( __light_rec l LT_SPOT . m t @ V3 { . x size ( float_cos . x inner ) ( float_cos . x outer ) } ( v3_neg dir ) power * 6.283185307179586 ( luminance power ) ) }
        Quad → {
            : V3 a ( v3_scale . m x . x w )
            : V3 b ( v3_scale . m y . x h )
            : V3 at ( v3_mad ( v3_mad . m t a -0.5 ) b -0.5 )
            // (its front is where -Z points: a × b is +Z, so the sides change places)
            ( __light_rec l LT_QUAD at b a power * ( v3_len ( v3_cross a b ) ) ( luminance power ) )
        }
    }
}

// The probabilities into the records.
@ lights_finish inout Lights l → v {
    ? == . l n 0 { ( __light_rec l LT_POINT ( v3_zero ) ( v3_zero ) ( v3_zero ) ( v3_zero ) 0.0 ) = . l n 0 ^ } {}
    : Alias a ( alias_new . l power )
    : ~ i k 0
    ~ < k . l n {
        ( vec_put [f32] . l rec + * 16 k 7 # f32 ? > . a sum 0.0 / ( vec_at [f] . l power k ) . a sum 0.0 )
        ( vec_put [f32] . l rec + * 16 k 11 ( vec_at [f32] . a keep k ) )
        ( vec_put [f32] . l rec + * 16 k 15 ( bits_to_f32 # i ( vec_at [i32] . a other k ) ) )
        = k + k 1
    }
    ? > . a sum 0.0 {} { = . l n 0 }
}

// ── instances ──

// Where things stand: the boxes for the top tree, and 16 numbers for each
// (bvh/kernel.nu); its own two are the instance's number and the first of its
// lights (-1: none).
: Stand { Boxes boxes ( Vec f32 ) rec }

@ stand_new → Stand { ^ @ Stand { ( boxes_new 0 ) ( vec_new [f32] ) } }

@ stand_add inout Stand s Built g Aff m i id i light0 → v { ( stand_leaning s g m id light0 0.0 0.0 0.0 ) }

// The same for what leans: `give` as in a Scatter, `root` where it stands, `most` the
// farthest lean of anything, a metre of height at a give of 1. Its two numbers are then
// the root and -give.
@ stand_leaning inout Stand s Built g Aff m i id i light0 f give f root f most → v {
    ? > . g ntri 0 {} { ^ }
    ?? ( aff_inverse m ) {
        T w → {
            : Box3 b ( box3_moved . g box m )
            : b leans & > give 0.0 > most 0.0
            : f pad ? leans * * give most ( f_max ( float_abs - . . b lo y root ) ( float_abs - . . b hi y root ) ) 0.0
            : V3 wide @ V3 { pad 0.0 pad }
            ( boxes_push . s boxes ( v3_sub . b lo wide ) ( v3_add . b hi wide ) )
            ( put4 . s rec . . w x x . . w y x . . w z x . . w t x )
            ( put4 . s rec . . w x y . . w y y . . w z y . . w t y )
            ( put4 . s rec . . w x z . . w y z . . w z z . . w t z )
            ( put_bits . s rec . g node0 ) ( put_bits . s rec . g tri0 )
            ? leans { ( vec_push [f32] . s rec # f32 root ) ( vec_push [f32] . s rec # f32 - 0.0 give ) } { ( put_bits . s rec id ) ( put_bits . s rec light0 ) }
        }
        // (flattened to nothing: there is nothing to see)
        F → {}
    }
}

// The instances in the order of their tree. They come behind `first` others: the
// tree's nodes count their entries from there.
: Top { ( Vec f32 ) nodes ( Vec f32 ) rec }

@ stand_tree Stand s i first i threads → Top {
    : Bvh8 t ( bvh8_from ( bvh2_build . s boxes 1 threads ) )
    : ~ i k 0
    ~ & > first 0 < k ( bvh8_len t ) {
        : i w + * 20 k 5
        ( vec_put [f32] . t words w ( bits_to_f32 + first ( f32_to_bits ( vec_at [f32] . t words w ) ) ) )
        = k + k 1
    }
    : ( Vec f32 ) rec ( vec_with_cap [f32] ( vec_len [f32] . s rec ) )
    ~ e . t order { ( vec_extend_range [f32] rec . s rec * 16 # i e 16 ) }
    ^ @ Top { ( vec_clone [f32] . t words ) rec }
}

// ── what a rough mirror gives back ──

: i SHARE_N 32

// For the cosine of the view (across, 32 steps of its square root) and roughness
// (down, 32 steps): the share of light a mirror of reflectance f returns is
// f · A + g · B, g its reflectance at the rim. What is missing from A + B went
// between the facets once more, and the kernel gives it back.
@ bake_share → ( Vec f32 ) {
    : i n SHARE_N
    : ( Vec f32 ) out ( vec_with_cap [f32] * 4 * n n )
    : ~ i y 0
    ~ < y n {
        : f rough / # f y # f - n 1
        : f a ( f_max 0.0012 * rough rough )
        : ~ i x 0
        ~ < x n {
            : f q / + # f x 0.5 # f n
            : f mu ( f_max 0.0004 * q q )
            : V3 v @ V3 { ( float_sqrt - 1.0 * mu mu ) 0.0 mu }
            : V3 t ( v3_unit @ V3 { * a . v x 0.0 . v z } )
            : f lv ( __smith a * mu mu )
            : ~ f ga 0.0
            : ~ f gb 0.0
            : i m 512
            : ~ i k 0
            ~ < k m {
                : f u1 / + # f k 0.5 # f m
                : f p * # f k 0.6180339887498949
                : f u2 - p ( float_floor p )
                : f z - * - 1.0 u1 + 1.0 . t z . t z
                : f s ( float_sqrt ( f_clamp - 1.0 * z z 0.0 1.0 ) )
                : f ph * 6.283185307179586 u2
                : V3 h0 @ V3 { + * s ( float_cos ph ) . t x * s ( float_sin ph ) + z . t z }
                : V3 h ( v3_unit @ V3 { * a . h0 x * a . h0 y ( f_max 0.000001 . h0 z ) } )
                : f vh ( v3_dot v h )
                : V3 l ( v3_sub ( v3_scale h * 2.0 vh ) v )
                ? > . l z 0.0 {
                    : f ll ( __smith a * . l z . l z )
                    : f w / + 1.0 lv + + 1.0 lv ll
                    : f c - 1.0 ( f_clamp vh 0.0 1.0 )
                    : f c2 * c c
                    : f f5 * * c2 c2 c
                    = ga + ga * w - 1.0 f5
                    = gb + gb * w f5
                } {}
                = k + k 1
            }
            ( put4 out / ga # f m / gb # f m 0.0 0.0 )
            = x + x 1
        }
        = y + y 1
    }
    ^ out
}

// The same for the surface of glass, `eta` its index over the outside's (or the
// other way round, seen from inside): the share that is reflected or goes through.
@ bake_glass_share ( Vec f32 ) out f eta → v {
    : i n SHARE_N
    : ~ i y 0
    ~ < y n {
        : f rough / # f y # f - n 1
        : f a ( f_max 0.0012 * rough rough )
        : ~ i x 0
        ~ < x n {
            : f q / + # f x 0.5 # f n
            : f mu ( f_max 0.0004 * q q )
            : V3 v @ V3 { ( float_sqrt - 1.0 * mu mu ) 0.0 mu }
            : V3 t ( v3_unit @ V3 { * a . v x 0.0 . v z } )
            : f lv ( __smith a * mu mu )
            : ~ f g 0.0
            : i m 256
            : ~ i k 0
            ~ < k m {
                : f u1 / + # f k 0.5 # f m
                : f p * # f k 0.6180339887498949
                : f z - * - 1.0 u1 + 1.0 . t z . t z
                : f s ( float_sqrt ( f_clamp - 1.0 * z z 0.0 1.0 ) )
                : f ph * 6.283185307179586 - p ( float_floor p )
                : V3 h ( v3_unit @ V3 { * a + * s ( float_cos ph ) . t x * a * s ( float_sin ph ) ( f_max 0.000001 + z . t z ) } )
                : f vh ( f_clamp ( v3_dot v h ) 0.0 1.0 )
                : f s2 / - 1.0 * vh vh * eta eta
                : f fr ? >= s2 1.0 1.0 ( __fresnel vh ( float_sqrt - 1.0 s2 ) eta )
                : f up - * . h z * 2.0 vh mu
                ? > up 0.0 { = g + g / * fr + 1.0 lv + + 1.0 lv ( __smith a * up up ) } {}
                ? < s2 1.0 {
                    : f dn - * . h z - / vh eta ( float_sqrt - 1.0 s2 ) / mu eta
                    ? < dn 0.0 { = g + g / * - 1.0 fr + 1.0 lv + + 1.0 lv ( __smith a * dn dn ) } {}
                } {}
                = k + k 1
            }
            ( put4 out / g # f m 0.0 0.0 0.0 )
            = x + x 1
        }
        = y + y 1
    }
}

@ __smith f a f zz → f { ^ * 0.5 - ( float_sqrt + 1.0 / * * a a - 1.0 ( f_min 1.0 zz ) ( f_max 1.0e-12 zz ) ) 1.0 }

@ __fresnel f c f ct f eta → f {
    : f a / - * eta c ct + * eta c ct
    : f b / - c * eta ct + c * eta ct
    ^ * 0.5 + * a a * b b
}

// Tables for every index of refraction the materials have; each material is told
// which: word 38, of the outside, and the one behind it, of the inside.
@ bake_glass ( Vec Material ) ms ( Vec f32 ) mats ( Vec f32 ) share → v {
    : ( Vec f ) known ( vec_new [f] )
    : ~ i k 0
    ~ < k ( vec_len [Material] ms ) {
        : Material m ( vec_at [Material] ms k )
        ? > . m transmit 0.0 {
            : f ior ( f_max 1.0001 . m ior )
            : ~ i at -1
            : ~ i j 0
            ~ < j ( vec_len [f] known ) { ? == ( vec_at [f] known j ) ior { = at j } {} = j + j 1 }
            ? < at 0 {
                = at ( vec_len [f] known )
                ( vec_push [f] known ior )
                ( bake_glass_share share ior )
                ( bake_glass_share share / 1.0 ior )
            } {}
            ( vec_put [f32] mats + * MAT_WORDS + k 1 38 ( bits_to_f32 + 1 * 2 at ) )
        } {}
        = k + k 1
    }
}
