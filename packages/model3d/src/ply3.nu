// model3d/ply3.nu — PLY: meshes, point clouds and 3-D Gaussian splats; text and
// both byte orders, elements and properties in any order.
//
//   ( ply3_read bytes )          → ! Scene String
//   ( ply3_write scene )         → ! ( Vec u ) String   the triangles, or the
//                                  points where it has none, or the splats
//   ( ply3_write_text scene )    → ! ( Vec u ) String   a mesh or points as text
//
// Vertices without faces are a part with no triangles: a point cloud. Colours
// are sRGB in the file. A texture named by a comment (`TextureFile`) becomes
// the material's.
//
// A file whose vertices have f_dc_0 … is one of splats, trained (f_dc, f_rest,
// opacity, scale, rot) or packed (chunks of 256). Trained scenes have their y
// down; the node that shows them turns them upright, half a turn about x, and the
// numbers stay the file's.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `pics.nu`
$ `splat.nu`
$ `textscan.nu`

// `kind`: 1 i8, 2 u8, 3 i16, 4 u16, 5 i32, 6 u32, 7 f32, 8 f64; `many`: that
// of the count, 0 for a property that is no list.
: PlyProp { String name i kind i many }

: PlyElem { String name i count ( Vec PlyProp ) props }

: PlyHead { i form i body ( Vec PlyElem ) elems String picture String why }

@ __kind ( Slice u ) t → i {
    ? | ( _tx_eq t `char` ) ( _tx_eq t `int8` ) { ^ 1 } {}
    ? | ( _tx_eq t `uchar` ) ( _tx_eq t `uint8` ) { ^ 2 } {}
    ? | ( _tx_eq t `short` ) ( _tx_eq t `int16` ) { ^ 3 } {}
    ? | ( _tx_eq t `ushort` ) ( _tx_eq t `uint16` ) { ^ 4 } {}
    ? | ( _tx_eq t `int` ) ( _tx_eq t `int32` ) { ^ 5 } {}
    ? | ( _tx_eq t `uint` ) ( _tx_eq t `uint32` ) { ^ 6 } {}
    ? | ( _tx_eq t `float` ) ( _tx_eq t `float32` ) { ^ 7 } {}
    ? | ( _tx_eq t `double` ) ( _tx_eq t `float64` ) { ^ 8 } {}
    ^ 0
}

inline @ __size i kind → i { ^ ? <= kind 2 1 ? <= kind 4 2 ? == kind 8 8 4 }

@ __bad_head s why → PlyHead { ^ @ PlyHead { 0 0 ( vec_new [PlyElem] ) ( string_new ) ( string_from why ) } }

// `form`: 1 text, 2 the low byte first, 3 the high byte first.
@ __head ( Slice u ) b → PlyHead {
    ? ( _tx_is b 0 `ply` ) {} { ^ ( __bad_head `it does not begin with 'ply'` ) }
    : i n ( slice_len [u] b )
    : ( Vec PlyElem ) elems ( vec_new [PlyElem] )
    : ~ String picture ( string_new )
    : ~ i form 0
    : ~ i at ( _tx_next_line b 0 )
    ~ < at n {
        : ( Slice u ) w ( _tx_word b at )
        ? ( _tx_eq w `end_header` ) {
            ? == form 0 { ^ ( __bad_head `no format line` ) } {}
            ^ @ PlyHead { form ( _tx_next_line b at ) elems picture ( string_new ) }
        } ? ( _tx_eq w `format` ) {
            : ( Slice u ) f0 ( _tx_word b at )
            = form ? ( _tx_eq f0 `ascii` ) 1 ? ( _tx_eq f0 `binary_little_endian` ) 2 ? ( _tx_eq f0 `binary_big_endian` ) 3 0
            ? == form 0 { ^ ( __bad_head `a format that is not known` ) } {}
        } ? ( _tx_eq w `comment` ) {
            // bounded: one line of the head
            ? ( _tx_eq ( _tx_word b at ) `TextureFile` ) { = picture ( _tx_string ( _tx_rest b at ) ) continue } {}
        } ? ( _tx_eq w `element` ) {
            // bounded: one word of the head
            : String name ( _tx_string ( _tx_word b at ) )
            : i was at
            : i count ( _tx_int b at )
            ? | < count 0 == was at { ^ ( __bad_head `an element without a count` ) } {}
            ? > ( vec_len [PlyElem] elems ) 64 { ^ ( __bad_head `too many elements` ) } {}
            ( vec_push [PlyElem] elems @ PlyElem { name count ( vec_new [PlyProp] ) } )
        } ? ( _tx_eq w `property` ) {
            : i e - ( vec_len [PlyElem] elems ) 1
            ? < e 0 { ^ ( __bad_head `a property of no element` ) } {}
            : ~ ( Slice u ) t ( _tx_word b at )
            : ~ i many 0
            ? ( _tx_eq t `list` ) {
                = many ( __kind ( _tx_word b at ) )
                ? | == many 0 >= many 7 { ^ ( __bad_head `a list counted by no whole number` ) } {}
                = t ( _tx_word b at )
            } {}
            : i kind ( __kind t )
            ? == kind 0 { ^ ( __bad_head `a type of property that is not known` ) } {}
            : ( Vec PlyProp ) into . ( vec_at [PlyElem] elems e ) props
            ? > ( vec_len [PlyProp] into ) 1024 { ^ ( __bad_head `too many properties` ) } {}
            // bounded: one word of the head
            ( vec_push [PlyProp] into @ PlyProp { ( _tx_string ( _tx_word b at ) ) kind many } )
        } {}
        = at ( _tx_next_line b at )
    }
    ^ ( __bad_head `no end_header` )
}

// ── numbers ──

// The bytes at `at` as a word, whichever comes first.
inline @ __word ( Slice u ) b i at i size b high → i {
    ? == size 1 { ^ # i ( slice_at [u] b at ) } {}
    ? == size 2 { : i v ( slice_u16_le b at ) ^ ? high | << & v 255 8 >> v 8 v } {}
    ? == size 4 { : i v ( slice_u32_le b at ) ^ ? high # i ( nurl_bswap32 # u64 v ) v } {}
    : i v ( slice_u64_le b at )
    ^ ? high # i ( nurl_bswap64 # u64 v ) v
}

inline @ __whole ( Slice u ) b i at i kind b high → i {
    : i v ( __word b at ( __size kind ) high )
    ? == kind 1 { ^ - v * 2 & v 128 } {}
    ? == kind 3 { ^ - v * 2 & v 32768 } {}
    ? == kind 5 { ^ - v * 2 & v 2147483648 } {}
    ^ v
}

inline @ __real ( Slice u ) b i at i kind b high → f {
    ? == kind 7 { ^ # f ( bits_to_f32 ( __word b at 4 high ) ) } {}
    ? == kind 8 { ^ ( bits_to_f64 ( __word b at 8 high ) ) } {}
    ^ # f ( __whole b at kind high )
}

// One property of every element, as column `to` of rows `wide` numbers wide.
simd @ __column ( Slice u ) b i from i stride i n i kind b high ( Slice f32 ) out i to i wide → v {
    ? & == kind 7 ! high {
        : ~ i k 0
        ~ < k n { ( slice_put [f32] out + * k wide to ( bits_to_f32 ( slice_u32_le b + from * k stride ) ) ) = k + k 1 }
        ^
    } {}
    : ~ i k 0
    ~ < k n { ( slice_put [f32] out + * k wide to # f32 ( __real b + from * k stride kind high ) ) = k + k 1 }
}

// ── the vertices ──

// Where the numbers of an element are: in the file, a row every `stride` bytes,
// or (a text, or rows of different lengths) in `cells`.
: PlyRows { i count i from i stride b high ( Vec f32 ) cells i wide ( Vec i ) at }

@ __prop PlyElem e s name → i {
    : ~ i k 0
    ~ p . e props {
        ? & == . p many 0 != 0 ( nurl_str_eq ( string_data . p name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ __prop_of PlyElem e s a s b2 s c → i {
    : i x ( __prop e a )
    ? >= x 0 { ^ x } {}
    : i y ( __prop e b2 )
    ? >= y 0 { ^ y } {}
    ^ ( __prop e c )
}

@ __take ( Slice u ) b PlyElem e PlyRows r i prop ( Slice f32 ) out i to i wide → v {
    ? < prop 0 { ^ } {}
    ? > . r stride 0 {
        ( __column b + . r from ( vec_at [i] . r at prop ) . r stride . r count . ( vec_at [PlyProp] . e props prop ) kind . r high out to wide )
        ^
    } {}
    : ( Slice f32 ) c ( slice_from_vec [f32] . r cells )
    : ~ i k 0
    ~ < k . r count { ( slice_put [f32] out + * k wide to ( slice_at [f32] c + * k . r wide prop ) ) = k + k 1 }
}

@ __three ( Slice u ) b PlyElem e PlyRows r s x s y s z → ( Vec f32 ) {
    : i a ( __prop e x )
    : i b2 ( __prop e y )
    : i c ( __prop e z )
    ? | | < a 0 < b2 0 < c 0 { ^ ( vec_new [f32] ) } {}
    // bounded: r's rows are in the file, and have these three numbers
    : ( Vec f32 ) out ( vec_zeroed [f32] * 3 . r count )
    ( __take b e r a ( slice_from_vec [f32] out ) 0 3 )
    ( __take b e r b2 ( slice_from_vec [f32] out ) 1 3 )
    ( __take b e r c ( slice_from_vec [f32] out ) 2 3 )
    ^ out
}

@ __full i kind → f { ^ ? >= kind 7 1.0 ? <= kind 2 255.0 ? <= kind 4 65535.0 4294967295.0 }

@ __colours ( Slice u ) b PlyElem e PlyRows r → ( Vec f32 ) {
    : i cr ( __prop_of e `red` `diffuse_red` `r` )
    : i cg ( __prop_of e `green` `diffuse_green` `g` )
    : i cb ( __prop_of e `blue` `diffuse_blue` `b` )
    ? | | < cr 0 < cg 0 < cb 0 { ^ ( vec_new [f32] ) } {}
    : i ca ( __prop_of e `alpha` `diffuse_alpha` `a` )
    // bounded: r's rows are in the file, and have three of these numbers
    : ( Vec f32 ) out ( vec_zeroed [f32] * 4 . r count )
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    ( __take b e r cr o 0 4 ) ( __take b e r cg o 1 4 ) ( __take b e r cb o 2 4 ) ( __take b e r ca o 3 4 )
    : ( Vec i ) kinds ( vec_new [i] )
    ( vec_push [i] kinds . ( vec_at [PlyProp] . e props cr ) kind ) ( vec_push [i] kinds . ( vec_at [PlyProp] . e props cg ) kind ) ( vec_push [i] kinds . ( vec_at [PlyProp] . e props cb ) kind )
    : f atop ? < ca 0 1.0 ( __full . ( vec_at [PlyProp] . e props ca ) kind )
    // (a byte has only so many values)
    // bounded: 256
    : ( Vec f32 ) lut ( vec_with_cap [f32] 256 )
    : ~ i k 0
    ~ < k 256 { ( vec_push [f32] lut # f32 ( srgb_to_linear / # f k 255.0 ) ) = k + k 1 }
    : ~ i c 0
    ~ < c 3 {
        : i kind ( vec_at [i] kinds c )
        : f top ( __full kind )
        = k c
        // (a byte of the file is one: nothing to look at twice)
        ? & == kind 2 > . r stride 0 { ~ < k * 4 . r count { ( slice_put [f32] o k ( vec_at [f32] lut & # i ( slice_at [f32] o k ) 255 ) ) = k + k 4 } } {}
        ~ < k * 4 . r count {
            : f x0 # f ( slice_at [f32] o k )
            : f x ? == 0.0 * 0.0 x0 x0 0.0
            ( slice_put [f32] o k ? == kind 2 ( vec_at [f32] lut & # i ( f_clamp x 0.0 255.0 ) 255 ) # f32 ( srgb_to_linear / x top ) )
            = k + k 4
        }
        = c + c 1
    }
    = k 3
    ~ < k * 4 . r count { ( slice_put [f32] o k # f32 ? < ca 0 1.0 / # f ( slice_at [f32] o k ) atop ) = k + k 4 }
    ^ out
}

// ── the faces ──

: PlyFaces { ( Vec u32 ) idx ( Vec f32 ) uv ( Vec i ) corners ( Vec i ) cut String why }

// A face of the corners gathered: one triangle, or as many as it takes.
@ __face PlyFaces out ( Vec f32 ) pos ( Vec f32 ) uvs → v {
    : i n ( vec_len [i] . out corners )
    ? < n 3 { ^ } {}
    ( vec_clear [i] . out cut )
    ? == n 3 { ( vec_push [i] . out cut 0 ) ( vec_push [i] . out cut 1 ) ( vec_push [i] . out cut 2 ) } {
        // bounded: a face's corners, as many as the file gives it
        : ( Vec V3 ) line ( vec_with_cap [V3] n )
        ~ v . out corners { ( vec_push [V3] line ( at3 pos v ) ) }
        ( _polygon_cut line . out cut )
    }
    : b uv == ( vec_len [f32] uvs ) * 2 n
    ~ c . out cut {
        ( vec_push [u32] . out idx # u32 ( vec_at [i] . out corners c ) )
        ? uv { ( vec_push [f32] . out uv ( vec_at [f32] uvs * 2 c ) ) ( vec_push [f32] . out uv # f32 - 1.0 # f ( vec_at [f32] uvs + * 2 c 1 ) ) } {}
    }
}

@ __is_corners String name → b { ^ | != 0 ( nurl_str_eq ( string_data name ) `vertex_indices` ) != 0 ( nurl_str_eq ( string_data name ) `vertex_index` ) }

// ── reading ──

: PlyWalk { i at String why }

@ ply3_read ( Slice u ) b → !Scene String { ^ ( ply3_read_around b ( around_none ) ) }

@ __fail s why → !Scene String { ^ @ !Scene String { F ( model_error `PLY` why ) } }

@ ply3_read_around ( Slice u ) b Around around → !Scene String {
    : PlyHead h ( __head b )
    ? > ( string_len . h why ) 0 { ^ ( __fail ( string_data . h why ) ) } {}
    : TxTens t ( _tx_tens )
    : ~ ( Vec PlyRows ) rows ( vec_new [PlyRows] )
    : ~ i vertex -1
    : ~ i k 0
    ~ e . h elems {
        ? & < vertex 0 != 0 ( nurl_str_eq ( string_data . e name ) `vertex` ) { = vertex k } {}
        = k + k 1
    }
    ? < vertex 0 { ^ ( __fail `it has no vertices` ) } {}
    : ~ i nv 0
    : ~ ( Vec f32 ) pos ( vec_new [f32] )
    : PlyFaces faces @ PlyFaces { ( vec_new [u32] ) ( vec_new [f32] ) ( vec_new [i] ) ( vec_new [i] ) ( string_new ) }
    // faces may come before the vertices they name: those are read once more
    : ~ i at . h body
    : ~ b late F
    = k 0
    ~ < k ( vec_len [PlyElem] . h elems ) {
        : PlyElem e ( vec_at [PlyElem] . h elems k )
        : b strips != 0 ( nurl_str_eq ( string_data . e name ) `tristrips` )
        : b face | strips != 0 ( nurl_str_eq ( string_data . e name ) `face` )
        : PlyRows r ( __rows b . h form e at ( vec_new [f32] ) )
        : PlyWalk w ? & face > nv 0 ( __faces b . h form e at t nv pos faces strips ) ? > . r stride 0 @ PlyWalk { + at * . r stride . e count ( string_new ) } ( __cells b . h form e at t . r cells )
        ? > ( string_len . w why ) 0 { ^ ( __fail ( string_data . w why ) ) } {}
        ? & face == nv 0 { = late T } {}
        = at . w at
        ? > at ( slice_len [u] b ) { ^ ( __fail `it ends before all of its elements` ) } {}
        ? == k vertex {
            = nv . e count
            = pos ( __three b e r `x` `y` `z` )
        } {}
        ( vec_push [PlyRows] rows r )
        = k + k 1
    }
    ? & late > nv 0 {
        = k 0
        ~ e . h elems {
            : b strips != 0 ( nurl_str_eq ( string_data . e name ) `tristrips` )
            ? & < k vertex | strips != 0 ( nurl_str_eq ( string_data . e name ) `face` ) {
                : PlyWalk w ( __faces b . h form e . ( vec_at [PlyRows] rows k ) from t nv pos faces strips )
                ? > ( string_len . w why ) 0 { ^ ( __fail ( string_data . w why ) ) } {}
            } {}
            = k + k 1
        }
    } {}
    : PlyElem e ( vec_at [PlyElem] . h elems vertex )
    : PlyRows r ( vec_at [PlyRows] rows vertex )
    ? & >= ( __prop e `f_dc_0` ) 0 >= ( __prop e `scale_0` ) 0 { ^ ( __trained b e r pos ) } {}
    ? >= ( __prop e `packed_position` ) 0 { ^ ( __packed b h rows vertex ) } {}
    ? & > nv 0 == ( vec_len [f32] pos ) 0 { ^ ( __fail `its vertices have no x, y and z` ) } {}
    : ~ Scene sc ( scene_new `` )
    : ~ Part p ( part_new -1 )
    = . p pos pos
    = . p nrm ( __three b e r `nx` `ny` `nz` )
    = . p col ( __colours b e r )
    : i pu ? >= ( __prop e `s` ) 0 ( __prop e `s` ) ( __prop_of e `u` `texture_u` `tu` )
    : i pv ? >= ( __prop e `t` ) 0 ( __prop e `t` ) ( __prop_of e `v` `texture_v` `tv` )
    ? & >= pu 0 >= pv 0 {
        // bounded: the rows are in the file, and have these two numbers
        : ( Vec f32 ) uv ( vec_zeroed [f32] * 2 nv )
        ( __take b e r pu ( slice_from_vec [f32] uv ) 0 2 )
        ( __take b e r pv ( slice_from_vec [f32] uv ) 1 2 )
        : ~ i j 1
        ~ < j * 2 nv { ( vec_put [f32] uv j # f32 - 1.0 # f ( vec_at [f32] uv j ) ) = j + j 2 }
        = . p uv uv
    } {}
    // bounded: the triangles once more
    = . p idx ( vec_clone [u32] . faces idx )
    // coordinates given for the corners of faces, not for vertices
    ? & > ( vec_len [f32] . faces uv ) 0 == ( vec_len [f32] . faces uv ) * 2 ( vec_len [u32] . faces idx ) { = p ( __corner_uv p . faces uv ) } {}
    ? > ( string_len . h picture ) 0 {
        : ~ Pics pics ( _pics_new )
        : ~ Material m ( material_new `texture` ( v3_all 1.0 ) 0.0 1.0 )
        = . m base_tex ( tex_ref ( _pics_texture pics sc around ( string_data . h picture ) T ) )
        = . p material ( scene_material sc m )
    } {}
    ? > nv 0 {
        : i m ( scene_mesh sc ( mesh_of_part `` p . p material ) )
        : i _n ( scene_node sc ( scene_node_new `` -1 ( mesh_at m ) ) )
    } {}
    ^ @ !Scene String { T sc }
}

// Rows of one length can be read where they lie. A size that the file cannot
// hold makes nothing here: what walks them finds it.
@ __rows ( Slice u ) b i form PlyElem e i at ( Vec f32 ) cells → PlyRows {
    : ~ i stride 0
    : ( Vec i ) places ( vec_new [i] )
    : ~ b even != form 1
    ~ p . e props {
        ( vec_push [i] places stride )
        = stride + stride ( __size . p kind )
        ? != . p many 0 { = even F } {}
    }
    : b fits & even & > stride 0 <= . e count / - ( slice_len [u] b ) at stride
    ^ @ PlyRows { . e count at ? fits stride 0 == form 3 cells ( vec_len [PlyProp] . e props ) places }
}

// Goes over an element that is text or has lists, keeping its single numbers.
@ __cells ( Slice u ) b i form PlyElem e i from TxTens t ( Vec f32 ) cells → PlyWalk {
    : i n ( slice_len [u] b )
    : i np ( vec_len [PlyProp] . e props )
    : ~ i at from
    ? == np 0 { ^ @ PlyWalk { at ( string_new ) } } {}
    // (every property takes a byte at least, but for lists that are empty)
    ? > . e count / - n at np { ^ @ PlyWalk { at ( string_from `it ends before all of its elements` ) } } {}
    // bounded: checked above: every one takes a byte that is left
    ( vec_reserve [f32] cells * np . e count )
    : ~ i k 0
    ~ < k . e count {
        ~ p . e props {
            : ~ i many 1
            ? != . p many 0 {
                ? == form 1 { ( _tx_space b at ) = many ( _tx_int b at ) } {
                    ? > ( __size . p many ) - n at { ^ @ PlyWalk { at ( string_from `it ends in a list` ) } } {}
                    = many ( __whole b at . p many == form 3 )
                    = at + at ( __size . p many )
                }
                ? | < many 0 > many - n at { ^ @ PlyWalk { at ( string_from `a list longer than the file` ) } } {}
            } {}
            : ~ f last 0.0
            : i size ( __size . p kind )
            ? & != form 1 > many / - n at size { ^ @ PlyWalk { at ( string_from `it ends before all of its elements` ) } } {}
            ? & != form 1 != . p many 0 { = at + at * many size } {
                : ~ i j 0
                ~ < j many {
                    ? == form 1 {
                        ( _tx_space b at )
                        : i was at
                        = last ( _tx_num b t at )
                        ? == was at { ^ @ PlyWalk { at ( string_from `something else where a number belongs` ) } } {}
                    } { = last ( __real b at . p kind == form 3 ) = at + at size }
                    = j + j 1
                }
            }
            ( vec_push [f32] cells # f32 last )
        }
        = k + k 1
    }
    ^ @ PlyWalk { at ( string_new ) }
}

@ __faces ( Slice u ) b i form PlyElem e i from TxTens t i nv ( Vec f32 ) pos PlyFaces out b strips → PlyWalk {
    : i n ( slice_len [u] b )
    : b high == form 3
    : ~ i at from
    ? == 0 ( vec_len [PlyProp] . e props ) { ^ @ PlyWalk { at ( string_new ) } } {}
    ? > . e count - n at { ^ @ PlyWalk { at ( string_from `it ends before all of its faces` ) } } {}
    ? < ( vec_len [f32] pos ) * 3 nv { ^ @ PlyWalk { at ( string_from `its vertices have no x, y and z` ) } } {}
    : ( Vec f32 ) uvs ( vec_new [f32] )
    // the plain case: a byte and three words, nothing else
    : PlyProp p0 ( vec_at [PlyProp] . e props 0 )
    : b plain & & & == form 2 == 1 ( vec_len [PlyProp] . e props ) & == . p0 many 2 | == . p0 kind 5 == . p0 kind 6 & ( __is_corners . p0 name ) ! strips
    : ~ i k 0
    ? plain {
        // bounded: no more than 13 bytes each allow
        ( vec_reserve [u32] . out idx * 3 ? > . e count / - n at 13 / - n at 13 . e count )
        ~ & < k . e count <= + at 13 n {
            : ( Slice u ) w ( slice_window [u] b at 13 )
            ? != # i ( slice_at [u] w 0 ) 3 { break } {}
            : i a ( slice_u32_le w 1 )
            : i b2 ( slice_u32_le w 5 )
            : i c ( slice_u32_le w 9 )
            ? | | >= a nv >= b2 nv >= c nv { ^ @ PlyWalk { at ( string_from `a face names a vertex that is not there` ) } } {}
            ( vec_push [u32] . out idx # u32 a ) ( vec_push [u32] . out idx # u32 b2 ) ( vec_push [u32] . out idx # u32 c )
            = at + at 13
            = k + k 1
        }
    } {}
    ~ < k . e count {
        ( vec_clear [i] . out corners )
        ( vec_clear [f32] uvs )
        ~ p . e props {
            : ~ i many 1
            : i size ( __size . p kind )
            ? != . p many 0 {
                ? == form 1 {
                    ( _tx_space b at )
                    : i was at
                    = many ( _tx_int b at )
                    ? == was at { ^ @ PlyWalk { at ( string_from `something else where a number belongs` ) } } {}
                } {
                    ? > ( __size . p many ) - n at { ^ @ PlyWalk { at ( string_from `it ends in a list` ) } } {}
                    = many ( __whole b at . p many high )
                    = at + at ( __size . p many )
                }
            } {}
            ? | < many 0 > many / - n at ? == form 1 1 size { ^ @ PlyWalk { at ( string_from `it ends before all of its faces` ) } } {}
            : b corners & != . p many 0 ( __is_corners . p name )
            : b coords & != . p many 0 != 0 ( nurl_str_eq ( string_data . p name ) `texcoord` )
            : ~ i j 0
            ~ < j many {
                : ~ f x 0.0
                ? == form 1 {
                    ( _tx_space b at )
                    : i was at
                    = x ( _tx_num b t at )
                    ? == was at { ^ @ PlyWalk { at ( string_from `something else where a number belongs` ) } } {}
                } { = x ( __real b at . p kind high ) = at + at size }
                ? corners {
                    ? & strips == x -1.0 { ( vec_push [i] . out corners -1 ) } {
                        ? & >= x 0.0 < x # f nv {} { ^ @ PlyWalk { at ( string_from `a face names a vertex that is not there` ) } }
                        ? == x ( float_floor x ) {} { ^ @ PlyWalk { at ( string_from `a face names a vertex by a number that is not whole` ) } }
                        ( vec_push [i] . out corners # i x )
                    }
                } {}
                ? coords { ( vec_push [f32] uvs # f32 x ) } {}
                = j + j 1
            }
        }
        ? strips { ( __strip out ) } { ( __face out pos uvs ) }
        = k + k 1
    }
    ^ @ PlyWalk { at ( string_new ) }
}

// Strips of triangles one after another, -1 between them.
@ __strip PlyFaces out → v {
    : ( Vec i ) c . out corners
    : ~ i from 0
    : ~ i k 0
    ~ < k ( vec_len [i] c ) {
        : i v ( vec_at [i] c k )
        ? < v 0 { = from + k 1 } {
            ? >= - k from 2 {
                : i a ( vec_at [i] c - k 2 )
                : i b2 ( vec_at [i] c - k 1 )
                : b odd == & - k from 1 1
                ? | | == a b2 == b2 v == a v {} {
                    ( vec_push [u32] . out idx # u32 a )
                    ( vec_push [u32] . out idx # u32 ? odd v b2 )
                    ( vec_push [u32] . out idx # u32 ? odd b2 v )
                }
            } {}
        }
        = k + k 1
    }
}

// p with a vertex for every different coordinate at each of its vertices. (Of
// one vertex' coordinates the last 64 are looked through: a file may give it a
// new one at every corner.)
@ __corner_uv Part p ( Vec f32 ) uv → Part {
    : i n ( part_vertices p )
    : i nc ( vec_len [u32] . p idx )
    // bounded: as many as the part has vertices
    : ( Vec i32 ) first ( vec_zeroed [i32] n )  // the last one made of it, + 1
    : ~ ( Vec i32 ) next ( vec_new [i32] )
    : ~ ( Vec u32 ) from ( vec_new [u32] )
    : ~ ( Vec f32 ) made ( vec_new [f32] )
    // bounded: as many as the part has corners
    : ( Vec u32 ) idx ( vec_zeroed [u32] nc )
    : ~ i k 0
    ~ < k nc {
        : i v # i ( vec_at [u32] . p idx k )
        : f32 a ( vec_at [f32] uv * 2 k )
        : f32 b2 ( vec_at [f32] uv + * 2 k 1 )
        : ~ i at - # i ( vec_at [i32] first v ) 1
        : ~ i looks 64
        ~ >= at 0 {
            ? & == # f ( vec_at [f32] made * 2 at ) # f a == # f ( vec_at [f32] made + * 2 at 1 ) # f b2 { break } {}
            = looks - looks 1
            = at ? > looks 0 - # i ( vec_at [i32] next at ) 1 -1
        }
        ? < at 0 {
            = at ( vec_len [u32] from )
            ( vec_push [u32] from # u32 v )
            ( vec_push [f32] made a ) ( vec_push [f32] made b2 )
            ( vec_push [i32] next ( vec_at [i32] first v ) )
            ( vec_put [i32] first v # i32 + at 1 )
        } {}
        ( vec_put [u32] idx k # u32 at )
        = k + k 1
    }
    : ~ Part q ( part_new . p material )
    ~ v from {
        ( push3 . q pos ( at3 . p pos # i v ) )
        ? > ( vec_len [f32] . p nrm ) 0 { ( push3 . q nrm ( at3 . p nrm # i v ) ) } {}
        ? > ( vec_len [f32] . p col ) 0 {
            : ~ i c 0
            ~ < c 4 { ( vec_push [f32] . q col ( vec_at [f32] . p col + * 4 # i v c ) ) = c + c 1 }
        } {}
    }
    = . q uv made
    = . q idx idx
    ^ q
}

// ── splats ──

@ __numbered PlyElem e s name i k → i {
    : ~ String w ( string_from name )
    ( string_push_int w k )
    ^ ( __prop e ( string_data w ) )
}

@ __trained ( Slice u ) b PlyElem e PlyRows r ( Vec f32 ) pos → !Scene String {
    : i n . r count
    ? & > n 0 == 0 ( vec_len [f32] pos ) { ^ ( __fail `its splats have no x, y and z` ) } {}
    : ~ i rest 0
    ~ & < rest 72 >= ( __numbered e `f_rest_` rest ) 0 { = rest + rest 1 }
    : i degree ? >= rest 72 4 ? >= rest 45 3 ? >= rest 24 2 ? >= rest 9 1 0
    : i per * + degree 1 + degree 1  // basis functions
    // bounded: the rows are in the file, with `rest` numbers each, of which `per` follows
    : ~ Splats s @ Splats { ( string_new ) degree pos ( vec_zeroed [f32] * 3 n ) ( vec_zeroed [f32] * 4 n ) ( vec_zeroed [f32] n ) ( vec_zeroed [f32] * * 3 per n ) }
    : ( Slice f32 ) size ( slice_from_vec [f32] . s size )
    : ( Slice f32 ) rot ( slice_from_vec [f32] . s rot )
    : ( Slice f32 ) alpha ( slice_from_vec [f32] . s alpha )
    : ( Slice f32 ) sh ( slice_from_vec [f32] . s sh )
    : ~ i c 0
    ~ < c 3 {
        ( __take b e r ( __numbered e `scale_` c ) size c 3 )
        ( __take b e r ( __numbered e `f_dc_` c ) sh c * 3 per )
        : ~ i j 1
        ~ < j per { ( __take b e r ( __numbered e `f_rest_` + * c - per 1 - j 1 ) sh + * 3 j c * 3 per ) = j + j 1 }
        = c + c 1
    }
    = c 0
    ~ < c 4 { ( __take b e r ( __numbered e `rot_` c ) rot ? == c 0 3 - c 1 4 ) = c + c 1 }
    : i po ( __prop e `opacity` )
    ( __take b e r po alpha 0 1 )
    : ~ i k 0
    ~ < k n {
        = c 0
        ~ < c 3 { ( slice_put [f32] size + * 3 k c # f32 ( float_exp # f ( slice_at [f32] size + * 3 k c ) ) ) = c + c 1 }
        ( slice_put [f32] alpha k # f32 ? < po 0 1.0 / 1.0 + 1.0 ( float_exp - 0.0 # f ( slice_at [f32] alpha k ) ) )
        ( _unit_turn rot k )
        = k + k 1
    }
    ^ @ !Scene String { T ( _splat_scene s ) }
}

inline @ __unorm i v i bits → f { : i m - << 1 bits 1 ^ / # f & v m # f m }

// Splats in chunks of 256, each number of 8 to 11 bits between the least and the
// most of its chunk.
@ __packed ( Slice u ) b PlyHead h ( Vec PlyRows ) rows i vertex → !Scene String {
    : ~ i kc -1
    : ~ i ks -1
    : ~ i k 0
    ~ e . h elems {
        ? != 0 ( nurl_str_eq ( string_data . e name ) `chunk` ) { = kc k } {}
        ? != 0 ( nurl_str_eq ( string_data . e name ) `sh` ) { = ks k } {}
        = k + k 1
    }
    : PlyElem e ( vec_at [PlyElem] . h elems vertex )
    : PlyRows r ( vec_at [PlyRows] rows vertex )
    : i n . r count
    ? < kc 0 { ^ ( __fail `packed splats without their chunks` ) } {}
    : PlyElem ce ( vec_at [PlyElem] . h elems kc )
    : PlyRows cr ( vec_at [PlyRows] rows kc )
    ? | | == . r stride 0 == . cr stride 0 < * 256 . cr count n { ^ ( __fail `packed splats without all of their chunks` ) } {}
    : i pp ( __prop e `packed_position` )
    : i pr ( __prop e `packed_rotation` )
    : i ps ( __prop e `packed_scale` )
    : i pc ( __prop e `packed_color` )
    ~ p . e props { ? != ( __size . p kind ) 4 { ^ ( __fail `packed splats of another size` ) } {} }
    ? | | < pr 0 < ps 0 < pc 0 { ^ ( __fail `packed splats without a turn, a size or a colour` ) } {}
    : ( Vec f32 ) lo ( __three b ce cr `min_x` `min_y` `min_z` )
    : ( Vec f32 ) hi ( __three b ce cr `max_x` `max_y` `max_z` )
    : ( Vec f32 ) slo ( __three b ce cr `min_scale_x` `min_scale_y` `min_scale_z` )
    : ( Vec f32 ) shi ( __three b ce cr `max_scale_x` `max_scale_y` `max_scale_z` )
    : ( Vec f32 ) clo ( __three b ce cr `min_r` `min_g` `min_b` )
    : ( Vec f32 ) chi ( __three b ce cr `max_r` `max_g` `max_b` )
    ? & > n 0 | | | == 0 ( vec_len [f32] lo ) == 0 ( vec_len [f32] hi ) == 0 ( vec_len [f32] slo ) == 0 ( vec_len [f32] shi ) { ^ ( __fail `chunks without their bounds` ) } {}
    : ~ i rest 0
    : ~ PlyElem se e
    : ~ PlyRows sr r
    ? >= ks 0 {
        = se ( vec_at [PlyElem] . h elems ks )
        = sr ( vec_at [PlyRows] rows ks )
        ? & > . sr stride 0 == . sr count n { ~ & < rest 45 >= ( __numbered se `f_rest_` rest ) 0 { = rest + rest 1 } } {}
    } {}
    : i degree ? >= rest 45 3 ? >= rest 24 2 ? >= rest 9 1 0
    : i per * + degree 1 + degree 1
    // bounded: the rows are in the file, 16 bytes each and `rest` more, of which `per` follows
    : ~ Splats s @ Splats { ( string_new ) degree ( vec_with_cap [f32] * 3 n ) ( vec_with_cap [f32] * 3 n ) ( vec_with_cap [f32] * 4 n ) ( vec_with_cap [f32] n ) ( vec_zeroed [f32] * * 3 per n ) }
    : ( Slice f32 ) sh ( slice_from_vec [f32] . s sh )
    : ~ i j 1
    ~ < j per {
        : ~ i c 0
        ~ < c 3 { ( __take b se sr ( __numbered se `f_rest_` + * c - per 1 - j 1 ) sh + * 3 j c * 3 per ) = c + c 1 }
        = j + j 1
    }
    = k 0
    ~ < k n {
        : i g / k 256
        : i row + . r from * k . r stride
        : i p ( __word b + row ( vec_at [i] . r at pp ) 4 . r high )
        : i q ( __word b + row ( vec_at [i] . r at pr ) 4 . r high )
        : i z ( __word b + row ( vec_at [i] . r at ps ) 4 . r high )
        : i col ( __word b + row ( vec_at [i] . r at pc ) 4 . r high )
        ( push3 . s pos ( __between ( at3 lo g ) ( at3 hi g ) p ) )
        : V3 ls ( __between ( at3 slo g ) ( at3 shi g ) z )
        ( push3 . s size @ V3 { ( float_exp . ls x ) ( float_exp . ls y ) ( float_exp . ls z ) } )
        // three of the turn's four numbers; the largest is made of them
        : f a * 1.4142135623730951 - ( __unorm >> q 20 10 ) 0.5
        : f b2 * 1.4142135623730951 - ( __unorm >> q 10 10 ) 0.5
        : f c * 1.4142135623730951 - ( __unorm q 10 ) 0.5
        : f m ( float_sqrt ( f_max 0.0 - 1.0 + + * a a * b2 b2 * c c ) )
        : i big >> q 30
        : Quat t ? == big 0 @ Quat { a b2 c m } ? == big 1 @ Quat { m b2 c a } ? == big 2 @ Quat { b2 m c a } @ Quat { b2 c m a }
        ( vec_push [f32] . s rot # f32 . t x ) ( vec_push [f32] . s rot # f32 . t y ) ( vec_push [f32] . s rot # f32 . t z ) ( vec_push [f32] . s rot # f32 . t w )
        : V3 u @ V3 { ( __unorm >> col 24 8 ) ( __unorm >> col 16 8 ) ( __unorm >> col 8 8 ) }
        : V3 rgb ? & > ( vec_len [f32] chi ) 0 > ( vec_len [f32] clo ) 0 ( v3_add ( at3 clo g ) ( v3_mul u ( v3_sub ( at3 chi g ) ( at3 clo g ) ) ) ) u
        : i at * * 3 per k
        ( slice_put [f32] sh at # f32 / - . rgb x 0.5 SH_C0 )
        ( slice_put [f32] sh + at 1 # f32 / - . rgb y 0.5 SH_C0 )
        ( slice_put [f32] sh + at 2 # f32 / - . rgb z 0.5 SH_C0 )
        ( vec_push [f32] . s alpha # f32 ( __unorm col 8 ) )
        = j 3
        ~ < j * 3 per {
            : f x # f ( slice_at [f32] sh + at j )
            ( slice_put [f32] sh + at j # f32 - * 8.0 ? == x 0.0 0.0 ? == x 255.0 1.0 / + x 0.5 256.0 4.0 )
            = j + j 1
        }
        = k + k 1
    }
    ^ @ !Scene String { T ( _splat_scene s ) }
}

@ __between V3 lo V3 hi i v → V3 {
    ^ ( v3_add lo ( v3_mul ( v3_sub hi lo ) @ V3 { ( __unorm >> v 21 11 ) ( __unorm >> v 11 10 ) ( __unorm v 11 ) } ) )
}

// ── writing ──

// Is every colour one that a byte says?
@ __bytes_do ( Vec f32 ) col → b {
    : ~ i k 0
    ~ < k ( vec_len [f32] col ) {
        : f x # f ( vec_at [f32] col k )
        : f y ? == & k 3 3 x ( linear_to_srgb x )
        ? & >= y -0.001 <= y 1.001 {} { ^ F }
        : f r / ( float_round * 255.0 y ) 255.0
        ? <= ( float_abs - x ? == & k 3 3 r ( srgb_to_linear r ) ) 1.0e-6 {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ __display f32 x b coverage → f { ^ ? coverage # f x ( linear_to_srgb # f x ) }

@ ply3_write Scene sc → !( Vec u ) String {
    ? > ( vec_len [Splats] . sc splats ) 0 { ^ ( splat_write_ply sc ) } {}
    ^ ( __write sc F )
}

@ ply3_write_text Scene sc → !( Vec u ) String { ^ ( __write sc T ) }

@ __write Scene sc b text → !( Vec u ) String {
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ @ !( Vec u ) String { F ( model_error `PLY` ( string_data wrong ) ) } } {}
    : TxTens t ( _tx_tens )
    : Pose pose ( pose_at sc -1 0.0 )
    : ( Vec FlatPart ) all ( _flat_parts sc pose )
    : ~ ( Vec Part ) parts ( vec_new [Part] )
    ~ f all { ( vec_push [Part] parts ( _flat_part sc pose f ) ) }
    // one element of vertices: what some have, all have
    : ~ i nv 0
    : ~ i nt 0
    : ~ b nrm F
    : ~ b uv F
    : ~ b col F
    : ~ b fine T
    ~ p parts {
        = nv + nv ( part_vertices p )
        = nt + nt ( part_triangles p )
        = nrm | nrm > ( vec_len [f32] . p nrm ) 0
        = uv | uv > ( vec_len [f32] . p uv ) 0
        = col | col > ( vec_len [f32] . p col ) 0
        ? fine { = fine ( __bytes_do . p col ) } {}
    }
    ? > nv 2147483647 { ^ @ !( Vec u ) String { F ( model_error `PLY` `more vertices than the format numbers` ) } } {}
    : ~ String o ( string_from `ply\nformat ` )
    ( string_push_str o ? text `ascii` `binary_little_endian` )
    ( string_push_str o ` 1.0\ncomment NURL model3d\nelement vertex ` )
    ( string_push_int o nv )
    ( string_push_str o `\nproperty float x\nproperty float y\nproperty float z\n` )
    ? nrm { ( string_push_str o `property float nx\nproperty float ny\nproperty float nz\n` ) } {}
    ? uv { ( string_push_str o `property float s\nproperty float t\n` ) } {}
    ? col { ( string_push_str o ? fine `property uchar red\nproperty uchar green\nproperty uchar blue\nproperty uchar alpha\n` `property float red\nproperty float green\nproperty float blue\nproperty float alpha\n` ) } {}
    ? > nt 0 { ( string_push_str o `element face ` ) ( string_push_int o nt ) ( string_push_str o `\nproperty list uchar int vertex_indices\n` ) } {}
    ( string_push_str o `end_header\n` )
    // bounded: the head of what is written
    : ( Vec u ) out ( slice_to_vec [u] ( string_bytes o ) )
    ( string_clear o )
    // bounded: what is written
    ( vec_reserve [u] out + * nv 48 * nt 13 )
    ~ p parts {
        : i n ( part_vertices p )
        : ~ i k 0
        ~ < k n {
            ( __three_out out o . p pos k 3 t text )
            ? nrm { ? > ( vec_len [f32] . p nrm ) 0 { ( __three_out out o . p nrm k 3 t text ) } { ( __one_out out o # f32 0.0 t text ) ( __one_out out o # f32 0.0 t text ) ( __one_out out o # f32 0.0 t text ) } } {}
            ? uv {
                : b has > ( vec_len [f32] . p uv ) 0
                ( __one_out out o ? has ( vec_at [f32] . p uv * 2 k ) # f32 0.0 t text )
                ( __one_out out o ? has # f32 - 1.0 # f ( vec_at [f32] . p uv + * 2 k 1 ) # f32 0.0 t text )
            } {}
            ? col {
                : b has > ( vec_len [f32] . p col ) 0
                : ~ i c 0
                ~ < c 4 {
                    : f x ? has ( __display ( vec_at [f32] . p col + * 4 k c ) == c 3 ) 1.0
                    ? fine {
                        : i v # i ( float_round * 255.0 ( f_clamp x 0.0 1.0 ) )
                        ? text { ( string_push_int o v ) ( string_push_char o 32 ) } { ( vec_push [u] out # u v ) }
                    } { ( __one_out out o # f32 x t text ) }
                    = c + c 1
                }
            } {}
            ? text { ( string_push_char o 10 ) } {}
            = k + k 1
        }
    }
    : ~ i base 0
    ~ p parts {
        : ~ i k 0
        ~ < k ( part_triangles p ) {
            ? text { ( string_push_char o 51 ) } { ( vec_push [u] out # u 3 ) }
            : ~ i c 0
            ~ < c 3 {
                : i v + base # i ( vec_at [u32] . p idx + * 3 k c )
                ? text { ( string_push_char o 32 ) ( string_push_int o v ) } { ( vec_push_word_u8 out v 4 F ) }
                = c + c 1
            }
            ? text { ( string_push_char o 10 ) } {}
            = k + k 1
        }
        = base + base ( part_vertices p )
    }
    ? text { ( bytes_extend_slice out ( string_bytes o ) ) } {}
    ^ @ !( Vec u ) String { T out }
}

@ __one_out ( Vec u ) out String o f32 x TxTens t b text → v {
    ? text { ( _tx_push_f32 o x t ) ( string_push_char o 32 ) } { ( vec_push_word_u8 out ( f32_to_bits x ) 4 F ) }
}

@ __three_out ( Vec u ) out String o ( Vec f32 ) v i k i wide TxTens t b text → v {
    ( __one_out out o ( vec_at [f32] v * wide k ) t text )
    ( __one_out out o ( vec_at [f32] v + * wide k 1 ) t text )
    ( __one_out out o ( vec_at [f32] v + * wide k 2 ) t text )
}
