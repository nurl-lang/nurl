// model3d/dae.nu — Collada 1.4 and 1.5, read.
//
//   ( dae_read bytes around ) → ! Scene String
//
// Geometry of every kind but lines and curves; materials of the common profile;
// nodes with every kind of transform, and nodes that stand for others; cameras,
// lights, skins and morph targets. The file's up axis and unit become a node
// above all others, so that its numbers stay what they are.
//
// Animations of a node's transforms become keys of its place, turn and size: at
// every time that one of its channels has a key, and between them where a curve
// or a wide turn needs it. A light has the strength its colour has: the format
// has no unit for it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `pics.nu`
$ `textscan.nu`
$ `xmlscan.nu`

: Dae { XmDoc d TxTens t Around around }

: DaeTrouble { String why }

@ __wrong inout DaeTrouble e s why → v { ? == 0 ( string_len . e why ) { ( string_push_str . e why why ) } {} }

inline @ __bad DaeTrouble e → b { ^ > ( string_len . e why ) 0 }

// ── numbers ──

@ __floats Dae x i k → ( Vec f ) {
    : ( Slice u ) t ( _xd_text . x d k )
    : ( Vec f ) out ( vec_new [f] )
    : i end ( __numbers x t out )
    ? != ( slice_byte t end ) 44 { ^ out } {}
    // a comma for the point, as a program writes it that heeds where it runs
    : ( Vec u ) c ( slice_to_vec [u] t )
    : ~ i q 0
    ~ < q ( vec_len [u] c ) { ? == # i ( vec_at [u] c q ) 44 { ( vec_put [u] c q # u 46 ) } {} = q + q 1 }
    ( vec_clear [f] out )
    : i _e ( __numbers x ( slice_from_vec [u] c ) out )
    ^ out
}

// All numbers of `t`; where they end.
@ __numbers Dae x ( Slice u ) t ( Vec f ) out → i {
    : ~ i at 0
    ~ T {
        ( _tx_space t at )
        : i was at
        : f v ( _tx_num t . x t at )
        ? == at was { ^ at } {}
        ( vec_push [f] out ? == 0.0 * 0.0 v v 0.0 )
    }
    ^ at
}

@ __one Dae x i k f or → f {
    ? < k 0 { ^ or } {}
    : ( Slice u ) t ( _xd_text . x d k )
    : ~ i at 0
    ( _tx_space t at )
    : f v ( _tx_num t . x t at )
    ^ ? == 0.0 * 0.0 v v or
}

@ __count_of ( Slice u ) t i or → i {
    : ~ i at 0
    : i v ( _tx_int t at )
    ^ ? | == at 0 < v 0 or v
}

@ __nth ( Vec f ) v i k f or → f { ^ ?? ( vec_get [f] v k ) { T x → x F → or } }

// ── materials ──

// What an effect or a material says a name is: the parameter `sid` in it.
@ __param Dae x i effect ( Slice u ) sid → i {
    ? | < effect 0 == 0 ( slice_len [u] sid ) { ^ -1 } {}
    : ~ i k + effect 1
    ~ < k ( _xd_end . x d effect ) {
        ? ( _xd_is . x d k `newparam` ) { ? ( slice_bytes_eq ( _xd_attr . x d k `sid` ) sid ) { ^ k } {} } {}
        = k + k 1
    }
    ^ -1
}

// The image element behind a texture's name: through a sampler and a surface, or
// at once.
@ __image Dae x i effect ( Slice u ) name → i {
    : ~ ( Slice u ) at name
    : ~ i hops 0
    ~ < hops 4 {
        : i p ( __param x effect at )
        ? < p 0 { break } {}
        : i direct ( _xd_inside . x d p `instance_image` )
        ? >= direct 0 { ^ ( _xd_named . x d ( _xd_attr . x d direct `url` ) ) } {}
        : i from ( _xd_inside . x d p `source` )
        : i init ( _xd_inside . x d p `init_from` )
        ? & < from 0 < init 0 { ^ -1 } {}
        = at ( _xd_text . x d ? >= from 0 from init )
        = hops + hops 1
    }
    : i k ( _xd_named . x d at )
    ^ ? & >= k 0 ( _xd_is . x d k `image` ) k -1
}

@ __texture Dae x i effect i slot b srgb inout Pics pics inout Scene sc → TexRef {
    : i t ( _xd_child . x d slot `texture` )
    ? < t 0 { ^ ( tex_none ) } {}
    : i im ( __image x effect ( _xd_attr . x d t `texture` ) )
    ? < im 0 { ^ ( tex_none ) } {}
    : i init ( _xd_child . x d im `init_from` )
    : i ref ( _xd_child . x d init `ref` )
    : ( Slice u ) address ( _xd_text . x d ? >= ref 0 ref init )
    : String plain ( _uri_plain ( string_bytes ( _xm_text address ) ) )
    : ~ String name ( string_trim plain )
    ? ( string_starts_with name `file://` ) { = name ( string_substr name 7 - ( string_len name ) 7 ) } {}
    ? == 0 ( string_len name ) { ^ ( tex_none ) } {}
    : ~ TexRef r ( tex_ref ( _pics_texture pics sc . x around ( string_data name ) srgb ) )
    : i lie ( _xd_child . x d t `extra` )
    ? >= lie 0 {
        : f su ( __one x ( _xd_inside . x d lie `repeatU` ) 1.0 )
        : f sv ( __one x ( _xd_inside . x d lie `repeatV` ) 1.0 )
        ? != su 0.0 { = . r su su } {}
        ? != sv 0.0 { = . r sv sv } {}
    } {}
    ^ r
}

@ __color Dae x i slot V3 or → V3 {
    : i c ( _xd_child . x d slot `color` )
    ? < c 0 { ^ or } {}
    : ( Vec f ) v ( __floats x c )
    ^ @ V3 { ( __nth v 0 . or x ) ( __nth v 1 . or y ) ( __nth v 2 . or z ) }
}

@ __material Dae x i k inout Pics pics inout Scene sc → i {
    : ~ String name ( _xm_text ( _xd_attr . x d k `name` ) )
    ? == 0 ( string_len name ) { = name ( _xm_text ( _xd_attr . x d k `id` ) ) } {}
    : ~ Material m ( material_new ( string_data name ) ( v3_all 0.8 ) 0.0 0.5 )
    : i effect ( _xd_named . x d ( _xd_attr . x d ( _xd_child . x d k `instance_effect` ) `url` ) )
    : i profile ( _xd_child . x d effect `profile_COMMON` )
    : i tech ( _xd_child . x d profile `technique` )
    : ~ i how ( _xd_child . x d tech `phong` )
    ? < how 0 { = how ( _xd_child . x d tech `blinn` ) } {}
    ? < how 0 { = how ( _xd_child . x d tech `lambert` ) } {}
    ? < how 0 { = how ( _xd_child . x d tech `constant` ) = . m unlit >= how 0 } {}
    ? >= how 0 {
        : i diffuse ( _xd_child . x d how `diffuse` )
        = . m base ( __color x diffuse ( v3_all ? >= diffuse 0 1.0 0.0 ) )
        = . m base_tex ( __texture x effect diffuse T pics sc )
        : i glow ( _xd_child . x d how `emission` )
        = . m emit ( __color x glow ( v3_zero ) )
        = . m emit_tex ( __texture x effect glow T pics sc )
        ? & >= . . m emit_tex tex 0 == 0.0 ( v3_len . m emit ) { = . m emit ( v3_all 1.0 ) } {}
        : i shine ( _xd_child . x d ( _xd_child . x d how `shininess` ) `float` )
        ? >= shine 0 {
            // (some write it from 0 to 1, of 128)
            : f s0 ( f_max 0.0 ( __one x shine 20.0 ) )
            : f s1 ? & > s0 0.0 <= s0 1.0 * 128.0 s0 s0
            = . m rough ( f_clamp ( float_sqrt / 2.0 + s1 2.0 ) 0.0 1.0 )
        } { = . m rough 1.0 }
        : f ior ( __one x ( _xd_child . x d ( _xd_child . x d how `index_of_refraction` ) `float` ) 1.5 )
        ? > ior 1.0 { = . m ior ior } {}
        // what is seen through
        : i through ( _xd_child . x d how `transparent` )
        : i amount ( _xd_child . x d ( _xd_child . x d how `transparency` ) `float` )
        ? | >= through 0 >= amount 0 {
            : ( Vec f ) c ( __floats x ( _xd_child . x d through `color` ) )
            : f a ( __one x amount 1.0 )
            : ( Slice u ) opaque ( _xd_attr . x d through `opaque` )
            : V3 rgb @ V3 { ( __nth c 0 0.0 ) ( __nth c 1 0.0 ) ( __nth c 2 0.0 ) }
            : f lum ( luminance rgb )
            : f alpha ? ( _tx_eq opaque `RGB_ZERO` ) - 1.0 * a lum ? ( _tx_eq opaque `RGB_ONE` ) * a lum ? ( _tx_eq opaque `A_ZERO` ) - 1.0 * a ( __nth c 3 0.0 ) * a ( __nth c 3 1.0 )
            // (nothing at all to be seen is how some write a solid)
            ? & > alpha 0.0 < alpha 1.0 { = . m alpha alpha = . m mode @ AlphaMode { Blend } } {}
            ? & >= ( _xd_child . x d through `texture` ) 0 >= . . m base_tex tex 0 { = . m mode @ AlphaMode { Blend } } {}
        } {}
    } {}
    // what exporters add
    : i bump ( _xd_inside . x d effect `bump` )
    ? >= bump 0 {
        = . m nrm_tex ( __texture x effect bump F pics sc )
        ? >= . . m nrm_tex tex 0 {
            : Texture h ( mem_dup ( vec_at [Texture] . sc textures . . m nrm_tex tex ) )
            ? ( _pic_is_grey . h img ) { = . . m nrm_tex tex ( scene_texture sc ( texture_new ( string_data . h name ) ( _pic_normals . h img 2.0 ) F ) ) } {}
        } {}
    } {}
    : i sides ( _xd_inside . x d effect `double_sided` )
    ? >= sides 0 { = . m two_sided != 0.0 ( __one x sides 0.0 ) } {}
    ^ ( scene_material sc m )
}

// ── geometry ──

// `same`: for each element the first that has its numbers; empty: not asked for.
: DaeSource { ( Vec f32 ) v i stride i offset i count ( Vec i ) same }

: DaeInput { i what i offset i set DaeSource from }

// Triangles of one material, with the place in the list of positions that each
// vertex has.
: DaePart { Part p String symbol ( Vec i32 ) places }

: i DAE_POS 0
: i DAE_NRM 1
: i DAE_UV 2
: i DAE_COL 3

@ __source Dae x i k → DaeSource {
    : DaeSource none @ DaeSource { ( vec_new [f32] ) 1 0 0 ( vec_new [i] ) }
    ? < k 0 { ^ none } {}
    : ( Vec f ) all ( __floats x ( _xd_child . x d k `float_array` ) )
    : i acc ( _xd_child . x d ( _xd_child . x d k `technique_common` ) `accessor` )
    : i n ( vec_len [f] all )
    : ~ i stride ( __count_of ( _xd_attr . x d acc `stride` ) 1 )
    : ~ i offset ( __count_of ( _xd_attr . x d acc `offset` ) 0 )
    ? | == stride 0 > stride 1024 { = stride 1 } {}
    ? > offset n { = offset n } {}
    : ~ i count ( __count_of ( _xd_attr . x d acc `count` ) 0 )
    ? > count / - n offset stride { = count / - n offset stride } {}
    : ( Vec f32 ) v ( vec_with_cap [f32] n )
    ~ q all { ( vec_push [f32] v # f32 q ) }
    ^ @ DaeSource { v stride offset count ( vec_new [i] ) }
}

// A normal that is written once for every corner is one all the same.
@ __merge DaeSource s i wide → v {
    : ~ ( HashMap i i ) firsts ( map_new [i i] )
    : ~ i k 0
    ~ < k . s count {
        : ~ i h 0
        : ~ i c 0
        ~ < c wide { = h ( hash_mix + * h 31 ( f64_to_bits ( __pick s k c 0.0 ) ) ) = c + c 1 }
        : ~ i first ?? ( map_get [i i] firsts h \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
        ? >= first 0 {
            = c 0
            ~ < c wide { ? != ( __pick s first c 0.0 ) ( __pick s k c 0.0 ) { = first k = c wide } { = c + c 1 } }
        } {
            = first k
            : ?i _s ( map_set [i i] firsts h k \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } )
        }
        ( vec_push [i] . s same first )
        = k + k 1
    }
}

inline @ __pick DaeSource s i k i c f or → f {
    ? | | < k 0 >= k . s count >= c . s stride { ^ or } {}
    ^ # f ( vec_at [f32] . s v + + . s offset * k . s stride c )
}

@ __meaning ( Slice u ) t → i {
    ? ( _tx_eq t `POSITION` ) { ^ DAE_POS } {}
    ? ( _tx_eq t `NORMAL` ) { ^ DAE_NRM } {}
    ? ( _tx_eq t `TEXCOORD` ) { ^ DAE_UV } {}
    ? ( _tx_eq t `COLOR` ) { ^ DAE_COL } {}
    ^ -1
}

@ __inputs Dae x i prim ( Vec DaeInput ) out → i {
    : ~ i width 0
    : ( Vec i ) all ( _xd_children . x d prim `input` )
    ~ k all {
        : i offset ( __count_of ( _xd_attr . x d k `offset` ) 0 )
        : i set ( __count_of ( _xd_attr . x d k `set` ) 0 )
        ? >= offset width { = width + offset 1 } {}
        : ( Slice u ) t ( _xd_attr . x d k `semantic` )
        : i source ( _xd_named . x d ( _xd_attr . x d k `source` ) )
        ? & ( _tx_eq t `VERTEX` ) >= source 0 {
            : ( Vec i ) inner ( _xd_children . x d source `input` )
            ~ q inner {
                : i w ( __meaning ( _xd_attr . x d q `semantic` ) )
                ? >= w 0 { ( vec_push [DaeInput] out @ DaeInput { w offset 0 ( __source x ( _xd_named . x d ( _xd_attr . x d q `source` ) ) ) } ) } {}
            }
        } {
            : i w ( __meaning t )
            ? >= w 0 {
                : DaeSource s0 ( __source x source )
                ( __merge s0 ? == w DAE_UV 2 ? == w DAE_COL 4 3 )
                ( vec_push [DaeInput] out @ DaeInput { w offset set s0 } )
            } {}
        }
    }
    ^ width
}

// The first input that means `what`, past `skip` of them; -1 for none.
@ __input ( Vec DaeInput ) all i what i skip → i {
    : ~ i left skip
    : ~ i k 0
    ~ q all {
        ? == . q what what { ? == left 0 { ^ k } { = left - left 1 } } {}
        = k + k 1
    }
    ^ -1
}

: DaeMaker { ( Vec DaeInput ) inputs i width i pos i nrm i uv i uv1 i col ( Dict i ) seen ( Vec i ) row b apart }

// Has every number of a row one input at most?
@ __apart ( Vec DaeInput ) inputs i width → b {
    : ( Vec b ) taken ( vec_zeroed [b] width )
    ~ q inputs {
        ? ( vec_at [b] taken . q offset ) { ^ F } {}
        ( vec_put [b] taken . q offset T )
    }
    ^ T
}

// The vertex that the numbers in `row` make.
@ __vertex DaeMaker m inout DaePart out → i {
    // (only where each number of the row has one meaning)
    ~ q . m inputs {
        ? & > ( vec_len [i] . . q from same ) 0 . m apart {
            ?? ( vec_get [i] . . q from same ( vec_at [i] . m row . q offset ) ) { T v → { ( vec_put [i] . m row . q offset v ) } F → {} }
        } {}
    }
    : ~ String key ( string_new )
    ~ v . m row { ( string_push_int key v ) ( string_push_char key 32 ) }
    ?? ( dict_get [i] . m seen ( string_data key ) ) { T v → { ^ v } F → {} }
    : i n ( part_vertices . out p )
    : b _s ( dict_set [i] . m seen ( string_data key ) n )
    : DaeInput ip ( vec_at [DaeInput] . m inputs . m pos )
    : i kp ( vec_at [i] . m row . ip offset )
    ( push3 . . out p pos @ V3 { ( __pick . ip from kp 0 0.0 ) ( __pick . ip from kp 1 0.0 ) ( __pick . ip from kp 2 0.0 ) } )
    ( vec_push [i32] . out places # i32 kp )
    ? >= . m nrm 0 {
        : DaeInput q ( vec_at [DaeInput] . m inputs . m nrm )
        : i k ( vec_at [i] . m row . q offset )
        ( push3 . . out p nrm @ V3 { ( __pick . q from k 0 0.0 ) ( __pick . q from k 1 0.0 ) ( __pick . q from k 2 0.0 ) } )
    } {}
    ? >= . m uv 0 {
        : DaeInput q ( vec_at [DaeInput] . m inputs . m uv )
        : i k ( vec_at [i] . m row . q offset )
        ( push2 . . out p uv ( __pick . q from k 0 0.0 ) - 1.0 ( __pick . q from k 1 0.0 ) )
    } {}
    ? >= . m uv1 0 {
        : DaeInput q ( vec_at [DaeInput] . m inputs . m uv1 )
        : i k ( vec_at [i] . m row . q offset )
        ( push2 . . out p uv1 ( __pick . q from k 0 0.0 ) - 1.0 ( __pick . q from k 1 0.0 ) )
    } {}
    ? >= . m col 0 {
        : DaeInput q ( vec_at [DaeInput] . m inputs . m col )
        : i k ( vec_at [i] . m row . q offset )
        : ~ i c 0
        ~ < c 4 { ( vec_push [f32] . . out p col # f32 ( __pick . q from k c 1.0 ) ) = c + c 1 }
    } {}
    ^ n
}

// The corners of one face, `count` of them (-1: all there are), as vertices.
@ __corners ( Slice u ) t inout i at i count DaeMaker m inout DaePart out ( Vec i ) into inout DaeTrouble e → v {
    : i places . . ( vec_at [DaeInput] . m inputs . m pos ) from count
    ( vec_clear [i] into )
    : ~ i k 0
    ~ | < count 0 < k count {
        : ~ i c 0
        ~ < c . m width {
            ( _tx_space t at )
            : i was at
            : i v ( _tx_int t at )
            ? == was at {
                ? & < count 0 == c 0 { ^ } {}
                ( __wrong e `a list of corners that ends too early` )
                ^
            } {}
            ( vec_put [i] . m row c v )
            = c + c 1
        }
        : i place ( vec_at [i] . m row . ( vec_at [DaeInput] . m inputs . m pos ) offset )
        ? | < place 0 >= place places { ( __wrong e `a face names a vertex that is not there` ) ^ } {}
        ( vec_push [i] into ( __vertex m out ) )
        = k + k 1
    }
}

@ __tri inout DaePart out i a i b2 i c → v { ( vec_push [u32] . . out p idx # u32 a ) ( vec_push [u32] . . out p idx # u32 b2 ) ( vec_push [u32] . . out p idx # u32 c ) }

@ __polygon inout DaePart out ( Vec i ) corners ( Vec i ) cut → v {
    : i n ( vec_len [i] corners )
    ? < n 3 { ^ } {}
    ? == n 3 { ( __tri out ( vec_at [i] corners 0 ) ( vec_at [i] corners 1 ) ( vec_at [i] corners 2 ) ) ^ } {}
    : ( Vec V3 ) line ( vec_with_cap [V3] n )
    ~ v corners { ( vec_push [V3] line ( at3 . . out p pos v ) ) }
    ( vec_clear [i] cut )
    ( _polygon_cut line cut )
    ~ k cut { ( vec_push [u32] . . out p idx # u32 ( vec_at [i] corners k ) ) }
}

@ __primitive Dae x i k inout DaeTrouble e → ?DaePart {
    : XmDoc d . x d
    : i kind ? ( _xd_is d k `triangles` ) 1 ? ( _xd_is d k `polylist` ) 2 ? ( _xd_is d k `polygons` ) 3 ? ( _xd_is d k `tristrips` ) 4 ? ( _xd_is d k `trifans` ) 5 0
    ? == kind 0 { ^ @ ?DaePart { F } } {}
    : ( Vec DaeInput ) inputs ( vec_new [DaeInput] )
    : i width ( __inputs x k inputs )
    ? > width 64 { ( __wrong e `a corner of too many numbers` ) ^ @ ?DaePart { F } } {}
    : i pos ( __input inputs DAE_POS 0 )
    ? < pos 0 { ^ @ ?DaePart { F } } {}
    : DaeMaker m @ DaeMaker { inputs width pos ( __input inputs DAE_NRM 0 ) ( __input inputs DAE_UV 0 ) ( __input inputs DAE_UV 1 ) ( __input inputs DAE_COL 0 ) ( dict_new [i] ) ( vec_zeroed [i] width ) ( __apart inputs width ) }
    : ~ DaePart out @ DaePart { ( part_new -1 ) ( _tx_string ( _xd_attr d k `material` ) ) ( vec_new [i32] ) }
    : ( Vec i ) corners ( vec_new [i] )
    : ( Vec i ) cut ( vec_new [i] )
    ? == kind 1 {
        : ( Vec i ) lists ( _xd_children d k `p` )
        ~ q lists {
            : ( Slice u ) t ( _xd_text d q )
            : ~ i at 0
            ( _tx_space t at )
            ~ & < at ( slice_len [u] t ) ! ( __bad e ) {
                ( __corners t at 3 m out corners e )
                ? ( __bad e ) {} { ( __tri out ( vec_at [i] corners 0 ) ( vec_at [i] corners 1 ) ( vec_at [i] corners 2 ) ) }
                ( _tx_space t at )
            }
        }
    } ? == kind 2 {
        : ( Slice u ) t ( _xd_text d ( _xd_child d k `p` ) )
        : ( Slice u ) counts ( _xd_text d ( _xd_child d k `vcount` ) )
        : ~ i at 0
        : ~ i ca 0
        ~ ! ( __bad e ) {
            ( _tx_space counts ca )
            : i was ca
            : i n ( _tx_int counts ca )
            ? | == was ca < n 0 { break } {}
            ( __corners t at n m out corners e )
            ? ( __bad e ) {} { ( __polygon out corners cut ) }
        }
    } {
        : ( Vec i ) lists ( _xd_children d k `` )
        ~ q0 lists {
            // (a polygon with holes: its outline)
            : i q ? ( _xd_is d q0 `ph` ) ( _xd_child d q0 `p` ) ? ( _xd_is d q0 `p` ) q0 -1
            ? & >= q 0 ! ( __bad e ) {
                : ( Slice u ) t ( _xd_text d q )
                : ~ i at 0
                ( __corners t at -1 m out corners e )
                : i n ( vec_len [i] corners )
                ? ( __bad e ) {} ? == kind 3 { ( __polygon out corners cut ) } {
                    : ~ i c 2
                    ~ < c n {
                        : i a ( vec_at [i] corners ? == kind 4 - c 2 0 )
                        : i b2 ( vec_at [i] corners - c 1 )
                        : i z ( vec_at [i] corners c )
                        ? | | == a b2 == b2 z == a z {} ? & == kind 4 == & c 1 1 { ( __tri out a z b2 ) } { ( __tri out a b2 z ) }
                        = c + c 1
                    }
                }
            } {}
        }
    }
    ? | ( __bad e ) == 0 ( vec_len [u32] . . out p idx ) { ^ @ ?DaePart { F } } {}
    ^ @ ?DaePart { T out }
}

@ __geometry Dae x i k inout DaeTrouble e → ( Vec DaePart ) {
    : ( Vec DaePart ) out ( vec_new [DaePart] )
    : ~ i mesh ( _xd_child . x d k `mesh` )
    ? < mesh 0 { = mesh ( _xd_child . x d k `convex_mesh` ) } {}
    : ( Vec i ) all ( _xd_children . x d mesh `` )
    ~ q all {
        ? ( __bad e ) { ^ out } {}
        ?? ( __primitive x q e ) { T p → { ( vec_push [DaePart] out p ) } F → {} }
    }
    ^ out
}

// ── what bends a geometry ──

// Joints by the names the file gives them, to be found when all nodes are made.
: DaeSkin { i skin ( Vec String ) names ( Vec i ) roots }

@ __words ( Slice u ) t → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i at 0
    ~ T {
        ( _tx_space t at )
        : ( Slice u ) w ( _tx_word t at )
        ? == 0 ( slice_len [u] w ) { ^ out } {}
        ( vec_push [String] out ( _xm_text w ) )
    }
    ^ out
}

@ __matrix ( Vec f ) v i at → Aff {
    : f o 0.0
    ^ @ Aff {
        @ V3 { ( __nth v at 1.0 ) ( __nth v + at 4 o ) ( __nth v + at 8 o ) } @ V3 { ( __nth v + at 1 o ) ( __nth v + at 5 1.0 ) ( __nth v + at 9 o ) }
        @ V3 { ( __nth v + at 2 o ) ( __nth v + at 6 o ) ( __nth v + at 10 1.0 ) } @ V3 { ( __nth v + at 3 o ) ( __nth v + at 7 o ) ( __nth v + at 11 o ) }
    }
}

// The input of `k` that means `t`: its source, and where it is in a row.
@ __semantic Dae x i k s t → i {
    : ( Vec i ) all ( _xd_children . x d k `input` )
    ~ q all { ? ( _tx_eq ( _xd_attr . x d q `semantic` ) t ) { ^ q } {} }
    ^ -1
}

@ __source_of Dae x i k s t → i { ^ ( _xd_named . x d ( _xd_attr . x d ( __semantic x k t ) `source` ) ) }

// Four joints for every place of the geometry, those that weigh most.
@ __weigh Dae x i skin ( Vec DaePart ) parts inout Skin out inout DaeTrouble e → ( Vec String ) {
    : XmDoc d . x d
    : i jo ( _xd_child d skin `joints` )
    : i from ( __source_of x jo `JOINT` )
    : ~ i list ( _xd_child d from `Name_array` )
    ? < list 0 { = list ( _xd_child d from `IDREF_array` ) } {}
    ? < list 0 { = list ( _xd_child d from `SIDREF_array` ) } {}
    : ( Vec String ) names ( __words ( _xd_text d list ) )
    : i nj ( vec_len [String] names )
    : ( Vec f ) shape ( __floats x ( _xd_child d skin `bind_shape_matrix` ) )
    : Aff bs ? >= ( vec_len [f] shape ) 16 ( __matrix shape 0 ) ( aff_one )
    : ( Vec f ) inv ( __floats x ( _xd_child d ( __source_of x jo `INV_BIND_MATRIX` ) `float_array` ) )
    : ~ i j 0
    ~ < j nj {
        : Aff m ( aff_mul ? >= ( vec_len [f] inv ) * 16 + j 1 ( __matrix inv * 16 j ) ( aff_one ) bs )
        ( push3 . out bind . m x ) ( push3 . out bind . m y ) ( push3 . out bind . m z ) ( push3 . out bind . m t )
        = j + j 1
    }
    : i vw ( _xd_child d skin `vertex_weights` )
    : ( Vec f ) weights ( __floats x ( _xd_child d ( __source_of x vw `WEIGHT` ) `float_array` ) )
    : i oj ( __count_of ( _xd_attr d ( __semantic x vw `JOINT` ) `offset` ) 0 )
    : i ow ( __count_of ( _xd_attr d ( __semantic x vw `WEIGHT` ) `offset` ) 1 )
    : ~ i width 1
    : ( Vec i ) ins ( _xd_children d vw `input` )
    ~ q ins { : i o ( __count_of ( _xd_attr d q `offset` ) 0 ) ? >= o width { = width + o 1 } {} }
    : ( Slice u ) counts ( _xd_text d ( _xd_child d vw `vcount` ) )
    : ( Slice u ) t ( _xd_text d ( _xd_child d vw `v` ) )
    : ( Vec i32 ) js ( vec_new [i32] )
    : ( Vec f32 ) ws ( vec_new [f32] )
    : ~ i at 0
    : ~ i ca 0
    ~ T {
        ( _tx_space counts ca )
        : i was ca
        : i n ( _tx_int counts ca )
        ? | == was ca < n 0 { break } {}
        : i row ( vec_len [i32] js )
        : ~ i c 0
        ~ < c 4 { ( vec_push [i32] js # i32 0 ) ( vec_push [f32] ws # f32 0.0 ) = c + c 1 }
        : ~ i k 0
        ~ < k n {
            : ~ i vj -1
            : ~ f vwt 0.0
            = c 0
            ~ < c width {
                ( _tx_space t at )
                : i w0 at
                : i v ( _tx_int t at )
                ? == w0 at { ( __wrong e `a skin with fewer weights than it says` ) ^ names } {}
                ? == c oj { = vj v } {}
                ? == c ow { = vwt ( __nth weights v 0.0 ) } {}
                = c + c 1
            }
            // (joint -1 is the shape as it was bound: nothing stands for it)
            ? & & >= vj 0 < vj nj > vwt 0.0 {
                : ~ i low 0
                = c 1
                ~ < c 4 { ? < # f ( vec_at [f32] ws + row c ) # f ( vec_at [f32] ws + row low ) { = low c } {} = c + c 1 }
                ? > vwt # f ( vec_at [f32] ws + row low ) { ( vec_put [f32] ws + row low # f32 vwt ) ( vec_put [i32] js + row low # i32 vj ) } {}
            } {}
            = k + k 1
        }
        : ~ f sum 0.0
        = c 0
        ~ < c 4 { = sum + sum # f ( vec_at [f32] ws + row c ) = c + c 1 }
        ? & > sum 0.0 > ( float_abs - sum 1.0 ) 1.0e-6 {
            = c 0
            ~ < c 4 { ( vec_put [f32] ws + row c # f32 / # f ( vec_at [f32] ws + row c ) sum ) = c + c 1 }
        } {}
    }
    ~ p parts {
        ~ place . p places {
            : i row * 4 # i place
            : ~ i c 0
            ~ < c 4 {
                ( vec_push [i32] . . p p joints ?? ( vec_get [i32] js + row c ) { T v → v F → # i32 0 } )
                ( vec_push [f32] . . p p weights ?? ( vec_get [f32] ws + row c ) { T v → v F → # f32 0.0 } )
                = c + c 1
            }
        }
    }
    ^ names
}

// The positions of the geometry of element k, as they are listed.
@ __positions Dae x i k → DaeSource {
    : i verts ( _xd_child . x d ( _xd_child . x d k `mesh` ) `vertices` )
    ^ ( __source x ( __source_of x verts `POSITION` ) )
}

@ __morphs Dae x i morph i base ( Vec DaePart ) parts ( Vec f ) weights → v {
    : XmDoc d . x d
    : i tg ( _xd_child d morph `targets` )
    : i from ( __source_of x tg `MORPH_TARGET` )
    : ~ i list ( _xd_child d from `IDREF_array` )
    ? < list 0 { = list ( _xd_child d from `Name_array` ) } {}
    : ( Vec String ) names ( __words ( _xd_text d list ) )
    : ( Vec f ) w ( __floats x ( _xd_child d ( __source_of x tg `MORPH_WEIGHT` ) `float_array` ) )
    : b relative ( _tx_eq ( _xd_attr d morph `method` ) `RELATIVE` )
    : DaeSource p0 ( __positions x base )
    : ~ i k 0
    ~ name names {
        : i g ( _xd_named d ( string_bytes name ) )
        ? & >= g 0 < k 1024 {
            : DaeSource p1 ( __positions x g )
            ~ p parts {
                : Morph m @ Morph { ( string_clone name ) ( vec_new [f32] ) ( vec_new [f32] ) }
                ~ place . p places {
                    : i at # i place
                    : ~ i c 0
                    ~ < c 3 {
                        : f a ( __pick p0 at c 0.0 )
                        : f b2 ( __pick p1 at c ? relative 0.0 a )
                        ( vec_push [f32] . m pos # f32 ? relative b2 - b2 a )
                        = c + c 1
                    }
                }
                ( vec_push [Morph] . . p p morphs m )
            }
            ( vec_push [f] weights ( __nth w k 0.0 ) )
        } {}
        = k + k 1
    }
}

// ── nodes ──

: DaeWorld {
    ( Vec i ) node_of  // the scene's node of each element, -1 for none
    ( Vec i ) made  // the scene's material, camera or light of each element
    ( Dict i ) meshes  // a geometry with its materials, once
    ( Vec DaeSkin ) skins
}

@ __transform_kind XmDoc d i k → i {
    ^ ? ( _xd_is d k `matrix` ) 1 ? ( _xd_is d k `translate` ) 2 ? ( _xd_is d k `rotate` ) 3 ? ( _xd_is d k `scale` ) 4 ? ( _xd_is d k `lookat` ) 5 ? ( _xd_is d k `skew` ) 6 0
}

@ __step i kind ( Vec f ) v → Aff {
    : V3 a @ V3 { ( __nth v 0 0.0 ) ( __nth v 1 0.0 ) ( __nth v 2 0.0 ) }
    ? == kind 1 { ^ ( __matrix v 0 ) } {}
    ? == kind 2 { ^ ( aff_move a ) } {}
    ? == kind 3 { ^ ( aff_trs ( v3_zero ) ( quat_axis a * ( __nth v 3 0.0 ) / 3.141592653589793 180.0 ) ( v3_all 1.0 ) ) } {}
    ? == kind 4 { ^ ( aff_trs ( v3_zero ) ( quat_one ) @ V3 { ( __nth v 0 1.0 ) ( __nth v 1 1.0 ) ( __nth v 2 1.0 ) } ) } {}
    ? == kind 5 { ^ ( aff_look a @ V3 { ( __nth v 3 0.0 ) ( __nth v 4 0.0 ) ( __nth v 5 -1.0 ) } @ V3 { ( __nth v 6 0.0 ) ( __nth v 7 1.0 ) ( __nth v 8 0.0 ) } ) } {}
    // skew: an angle, the axis that leans, and the way it leans
    : V3 r ( v3_unit_or @ V3 { ( __nth v 1 0.0 ) ( __nth v 2 0.0 ) ( __nth v 3 0.0 ) } @ V3 { 0.0 1.0 0.0 } )
    : V3 w0 @ V3 { ( __nth v 4 0.0 ) ( __nth v 5 0.0 ) ( __nth v 6 0.0 ) }
    : V3 w ( v3_unit_or ( v3_mad w0 r - 0.0 ( v3_dot w0 r ) ) ( v3_zero ) )
    : f k ( float_tan * . a x / 3.141592653589793 180.0 )
    ^ @ Aff { ( v3_mad @ V3 { 1.0 0.0 0.0 } w * k . r x ) ( v3_mad @ V3 { 0.0 1.0 0.0 } w * k . r y ) ( v3_mad @ V3 { 0.0 0.0 1.0 } w * k . r z ) ( v3_zero ) }
}

@ __bound Dae x i use ( Slice u ) symbol inout DaeWorld w inout Pics pics inout Scene sc → i {
    : i tc ( _xd_child . x d ( _xd_child . x d use `bind_material` ) `technique_common` )
    : ( Vec i ) all ( _xd_children . x d tc `instance_material` )
    : ~ i to -1
    ~ k all { ? & < to 0 ( slice_bytes_eq ( _xd_attr . x d k `symbol` ) symbol ) { = to ( _xd_named . x d ( _xd_attr . x d k `target` ) ) } {} }
    // (some name the material itself)
    ? < to 0 { = to ( _xd_named . x d symbol ) } {}
    ? < to 0 { ^ -1 } {}
    ? ( _xd_is . x d to `material` ) {} { ^ -1 }
    : i had ( vec_at [i] . w made to )
    ? >= had 0 { ^ had } {}
    : i m ( __material x to pics sc )
    ( vec_put [i] . w made to m )
    ^ m
}

// The mesh that `use`, an instance of a geometry or a controller, shows.
: DaeShown { i mesh i skin }

@ __shown Dae x i use inout DaeWorld w inout Pics pics inout Scene sc inout DaeTrouble e → DaeShown {
    : XmDoc d . x d
    : DaeShown none @ DaeShown { -1 -1 }
    : i first ( _xd_named d ( _xd_attr d use `url` ) )
    ? < first 0 { ^ none } {}
    // controllers one on another, down to the geometry
    : ~ i skin -1
    : ~ i morph -1
    : ~ i at first
    : ~ i hops 0
    ~ & >= at 0 ( _xd_is d at `controller` ) {
        ? > hops 8 { ^ none } {}
        : i s0 ( _xd_child d at `skin` )
        : i m0 ( _xd_child d at `morph` )
        ? >= s0 0 { ? < skin 0 { = skin s0 } {} = at ( _xd_named d ( _xd_attr d s0 `source` ) ) } { = morph m0 = at ( _xd_named d ( _xd_attr d m0 `source` ) ) }
        = hops + hops 1
    }
    ? < at 0 { ^ none } {}
    ? ( _xd_is d at `geometry` ) {} { ^ none }
    : ( Vec i ) prims ( _xd_children d ( _xd_child d at `mesh` ) `` )
    : ~ String key ( string_new )
    ( string_push_int key first )
    ~ q prims {
        : ( Slice u ) symbol ( _xd_attr d q `material` )
        ? > ( slice_len [u] symbol ) 0 { ( string_push_char key 32 ) ( string_push_int key ( __bound x use symbol w pics sc ) ) } {}
    }
    : ~ i mesh ?? ( dict_get [i] . w meshes ( string_data key ) ) { T v → v F → -1 }
    ? & >= mesh 0 < skin 0 { ^ @ DaeShown { mesh -1 } } {}
    : ( Vec DaePart ) parts ( __geometry x at e )
    ? ( __bad e ) { ^ none } {}
    : ~ String name ( _xm_text ( _xd_attr d at `name` ) )
    ? == 0 ( string_len name ) { = name ( _xm_text ( _xd_attr d at `id` ) ) } {}
    : ~ Mesh m ( mesh_new ( string_data name ) )
    ? >= morph 0 { ( __morphs x morph at parts . m weights ) } {}
    : ~ i sk -1
    ? >= skin 0 {
        : ~ Skin made @ Skin { ( string_clone name ) ( vec_new [i] ) ( vec_new [f32] ) -1 }
        : ( Vec String ) names ( __weigh x skin parts made e )
        ? ( __bad e ) { ^ none } {}
        = sk ( scene_skin sc made )
        : ( Vec i ) roots ( vec_new [i] )
        : ( Vec i ) sks ( _xd_children d use `skeleton` )
        ~ q sks { : i r ( _xd_named d ( _xd_text d q ) ) ? >= r 0 { ( vec_push [i] roots r ) } {} }
        ( vec_push [DaeSkin] . w skins @ DaeSkin { sk names roots } )
    } {}
    ? < mesh 0 {
        ~ p parts {
            : ~ Part q ( mem_dup . p p )
            = . q material ( __bound x use ( string_bytes . p symbol ) w pics sc )
            ( vec_push [Part] . m parts q )
        }
        = mesh ( scene_mesh sc m )
        : b _s ( dict_set [i] . w meshes ( string_data key ) mesh )
    } {}
    ^ @ DaeShown { mesh sk }
}

@ __camera Dae x i k inout Scene sc → i {
    : XmDoc d . x d
    : i tc ( _xd_child d ( _xd_child d k `optics` ) `technique_common` )
    : ~ String name ( _xm_text ( _xd_attr d k `name` ) )
    ? == 0 ( string_len name ) { = name ( _xm_text ( _xd_attr d k `id` ) ) } {}
    : f deg / 3.141592653589793 180.0
    : i o ( _xd_child d tc `orthographic` )
    : i p ? >= o 0 o ( _xd_child d tc `perspective` )
    : ~ Camera c ( camera_new ( string_data name ) 0.8 )
    : f aspect ( __one x ( _xd_child d p `aspect_ratio` ) 0.0 )
    = . c aspect ( f_max 0.0 aspect )
    = . c near ( f_max 0.0 ( __one x ( _xd_child d p `znear` ) 0.1 ) )
    = . c far ( f_max 0.0 ( __one x ( _xd_child d p `zfar` ) 0.0 ) )
    ? >= o 0 {
        : f xm ( __one x ( _xd_child d p `xmag` ) 0.0 )
        : f ym ( __one x ( _xd_child d p `ymag` ) 0.0 )
        = . c half_height ? > ym 0.0 ym ? & > xm 0.0 > aspect 0.0 / xm aspect ? > xm 0.0 xm 1.0
        ? & > xm 0.0 > ym 0.0 { = . c aspect / xm ym } {}
    } {
        : f xf * deg ( __one x ( _xd_child d p `xfov` ) 0.0 )
        : f yf * deg ( __one x ( _xd_child d p `yfov` ) 0.0 )
        ? > yf 0.0 { = . c yfov yf } ? > xf 0.0 { = . c yfov * 2.0 ( float_atan2 / ( float_tan * 0.5 xf ) ? > aspect 0.0 aspect 1.0 1.0 ) } {}
        ? & & > xf 0.0 > yf 0.0 == aspect 0.0 { = . c aspect / ( float_tan * 0.5 xf ) ( float_tan * 0.5 yf ) } {}
    }
    ^ ( scene_camera sc c )
}

// -1 for a light from everywhere, which a scene has as its sky.
@ __light Dae x i k inout Scene sc → i {
    : XmDoc d . x d
    : i tc ( _xd_child d k `technique_common` )
    : i sun ( _xd_child d tc `directional` )
    : i point ( _xd_child d tc `point` )
    : i spot ( _xd_child d tc `spot` )
    ? & & < sun 0 < point 0 < spot 0 { ^ -1 } {}
    : i of ? >= sun 0 sun ? >= point 0 point spot
    : ~ String name ( _xm_text ( _xd_attr d k `name` ) )
    ? == 0 ( string_len name ) { = name ( _xm_text ( _xd_attr d k `id` ) ) } {}
    : ( Vec f ) c ( __floats x ( _xd_child d of `color` ) )
    : V3 rgb @ V3 { ( f_max 0.0 ( __nth c 0 1.0 ) ) ( f_max 0.0 ( __nth c 1 1.0 ) ) ( f_max 0.0 ( __nth c 2 1.0 ) ) }
    : f most ( f_max . rgb x ( f_max . rgb y . rgb z ) )
    : ~ Light l ( light_new ( string_data name ) ? >= sun 0 @ LightKind { Sun } ? >= point 0 @ LightKind { Point } @ LightKind { Spot } ? > most 0.0 ( v3_scale rgb / 1.0 most ) rgb most )
    ? & < sun 0 < point 0 {
        // (the angle is the whole of the cone's)
        = . l outer ( f_clamp * 0.5 * / 3.141592653589793 180.0 ( __one x ( _xd_child d of `falloff_angle` ) 90.0 ) 0.001 1.5707963 )
    } {}
    ^ ( scene_light sc l )
}

@ __put_node Dae x i k i parent i depth inout DaeWorld w inout Pics pics inout Scene sc inout DaeTrouble e → v {
    ? ( __bad e ) { ^ } {}
    ? > depth 200 { ( __wrong e `nodes more than 200 deep, or that stand for themselves` ) ^ } {}
    ? > ( vec_len [SceneNode] . sc nodes ) 200000 { ( __wrong e `its nodes unfold to more than 200000` ) ^ } {}
    : XmDoc d . x d
    : ~ String name ( _xm_text ( _xd_attr d k `name` ) )
    ? == 0 ( string_len name ) { = name ( _xm_text ( _xd_attr d k `id` ) ) } {}
    : ( Vec i ) all ( _xd_children d k `` )
    // where it is
    : ~ Aff m ( aff_one )
    : ~ i steps 0
    ~ q all {
        : i kind ( __transform_kind d q )
        ? > kind 0 { = m ( aff_mul m ( __step kind ( __floats x q ) ) ) = steps + steps 1 } {}
    }
    : Trs t ( aff_split m )
    : ~ What shows ( nothing )
    : ~ ( Vec DaeShown ) more ( vec_new [DaeShown] )
    ~ q all {
        ? | ( _xd_is d q `instance_geometry` ) ( _xd_is d q `instance_controller` ) {
            : DaeShown s0 ( __shown x q w pics sc e )
            ? ( __bad e ) { ^ } {}
            ? >= . s0 mesh 0 {
                ? < . shows mesh 0 { = . shows mesh . s0 mesh = . shows skin . s0 skin } { ( vec_push [DaeShown] more s0 ) }
            } {}
        } {}
        ? ( _xd_is d q `instance_camera` ) {
            : i c ( _xd_named d ( _xd_attr d q `url` ) )
            ? >= c 0 {
                ? < ( vec_at [i] . w made c ) 0 { ( vec_put [i] . w made c ( __camera x c sc ) ) } {}
                = . shows camera ( vec_at [i] . w made c )
            } {}
        } {}
        ? ( _xd_is d q `instance_light` ) {
            : i c ( _xd_named d ( _xd_attr d q `url` ) )
            ? >= c 0 {
                ? < ( vec_at [i] . w made c ) 0 { ( vec_put [i] . w made c ( __light x c sc ) ) } {}
                = . shows light ( vec_at [i] . w made c )
            } {}
        } {}
    }
    : ~ SceneNode n ( scene_node_new ( string_data name ) parent shows )
    = . n m m
    = . n trs == steps 0
    = . n t . t t
    = . n r . t r
    = . n s . t s
    : i me ( scene_node sc n )
    ? < ( vec_at [i] . w node_of k ) 0 { ( vec_put [i] . w node_of k me ) } {}
    ~ s0 more {
        : ~ What also ( nothing )
        = . also mesh . s0 mesh
        = . also skin . s0 skin
        : i _n ( scene_node sc ( scene_node_new ( string_data name ) me also ) )
    }
    ~ q all {
        ? ( _xd_is d q `node` ) { ( __put_node x q me + depth 1 w pics sc e ) } {}
        ? ( _xd_is d q `instance_node` ) {
            : i to ( _xd_named d ( _xd_attr d q `url` ) )
            ? & >= to 0 ( _xd_is d ? >= to 0 to 0 `node` ) { ( __put_node x to me + depth 1 w pics sc e ) } {}
        } {}
    }
}

// ── joints ──

// The node called `name`: by its sid under one of the roots, by its sid or its
// id anywhere.
@ __joint Dae x DaeWorld w String name ( Vec i ) roots → i {
    : XmDoc d . x d
    ~ r roots {
        : ~ i k r
        ~ < k ( _xd_end d r ) {
            ? & >= ( vec_at [i] . w node_of k ) 0 ( slice_bytes_eq ( _xd_attr d k `sid` ) ( string_bytes name ) ) { ^ ( vec_at [i] . w node_of k ) } {}
            = k + k 1
        }
    }
    : i id ( _xd_named d ( string_bytes name ) )
    ? >= id 0 { ? >= ( vec_at [i] . w node_of id ) 0 { ^ ( vec_at [i] . w node_of id ) } {} } {}
    ^ -1
}

@ __tie Dae x DaeWorld w inout Scene sc inout DaeTrouble e → v {
    // sids of all nodes, for those that no root leads to
    : ~ ( Dict i ) sids ( dict_new [i] )
    ? > ( vec_len [DaeSkin] . w skins ) 0 {
        : ~ i k 0
        ~ < k ( vec_len [i] . w node_of ) {
            : i n ( vec_at [i] . w node_of k )
            ? >= n 0 {
                : ( Slice u ) sid ( _xd_attr . x d k `sid` )
                ? & > ( slice_len [u] sid ) 0 < ( _dict_find [i] sids sid ) 0 { : b _s ( dict_set_bytes [i] sids sid n ) } {}
            } {}
            = k + k 1
        }
    } {}
    ~ q . w skins {
        : Skin s0 ( vec_at [Skin] . sc skins . q skin )
        // under more than a few roots each name is looked for in all of them
        : b few < * ( vec_len [i] . q roots ) ( vec_len [String] . q names ) 20000
        ~ name . q names {
            : ~ i n ? few ( __joint x w name . q roots ) -1
            ? < n 0 { = n ?? ( dict_get [i] sids ( string_data name ) ) { T v → v F → -1 } } {}
            ? < n 0 { ( __wrong e `a skin names a joint that is not there` ) ^ } {}
            ( vec_push [i] . s0 joints n )
        }
    }
}

// ── animations ──

// `part`: which number of the transform `of` it moves, -1 for all of them.
// `how`: 0 steps, 1 straight, 2 Bézier.
: DaeChannel { i node i of i kind i part ( Vec f ) times ( Vec f ) values i wide ( Vec i ) how ( Vec f ) inwards ( Vec f ) outwards }

@ __input_floats Dae x i sampler s what → ( Vec f ) { ^ ( __floats x ( _xd_child . x d ( __source_of x sampler what ) `float_array` ) ) }

@ __channel Dae x DaeWorld w i k → ?DaeChannel {
    : XmDoc d . x d
    : ?DaeChannel none @ ?DaeChannel { F }
    : ( Slice u ) target ( _xd_attr d k `target` )
    : i n ( slice_len [u] target )
    : ~ i s0 0
    ~ & < s0 n != ( slice_byte target s0 ) 47 { = s0 + s0 1 }
    ? >= s0 n { ^ none } {}
    : i of_node ( _xd_named d ( slice_window [u] target 0 s0 ) )
    ? < of_node 0 { ^ none } {}
    ? < ( vec_at [i] . w node_of of_node ) 0 { ^ none } {}
    : ~ i s1 + s0 1
    ~ & & < s1 n != ( slice_byte target s1 ) 46 != ( slice_byte target s1 ) 40 { = s1 + s1 1 }
    : ( Slice u ) sid ( slice_window [u] target + s0 1 - - s1 s0 1 )
    : ~ i of -1
    : ( Vec i ) all ( _xd_children d of_node `` )
    ~ q all { ? & & < of 0 > ( __transform_kind d q ) 0 ( slice_bytes_eq ( _xd_attr d q `sid` ) sid ) { = of q } {} }
    ? < of 0 { ^ none } {}
    : i kind ( __transform_kind d of )
    : ~ i part -1
    ? < s1 n {
        : ( Slice u ) rest ( slice_window [u] target + s1 1 - - n s1 1 )
        ? == ( slice_byte target s1 ) 46 {
            = part ? ( _tx_eq rest `X` ) 0 ? ( _tx_eq rest `Y` ) 1 ? ( _tx_eq rest `Z` ) 2 ? ( _tx_eq rest `ANGLE` ) 3 -2
        } {
            : ~ i at 0
            : i a ( _tx_int rest at )
            ? == ( slice_byte rest + at 1 ) 40 {
                = at + at 2
                : i b2 ( _tx_int rest at )
                = part + * 4 ( __of_four b2 ) ( __of_four a )
            } { = part ( __of_four a ) }
        }
        ? == part -2 { ^ none } {}
    } {}
    : i sampler ( _xd_named d ( _xd_attr d k `source` ) )
    : ( Vec f ) times ( __input_floats x sampler `INPUT` )
    : ( Vec f ) values ( __input_floats x sampler `OUTPUT` )
    : i nt ( vec_len [f] times )
    ? == nt 0 { ^ none } {}
    : i wide / ( vec_len [f] values ) nt
    ? | == wide 0 > wide 16 { ^ none } {}
    : ~ i t 1
    ~ < t nt { ? < ( vec_at [f] times t ) ( vec_at [f] times - t 1 ) { ^ none } {} = t + t 1 }
    : ( Vec String ) kinds ( __words ( _xd_text d ( _xd_child d ( __source_of x sampler `INTERPOLATION` ) `Name_array` ) ) )
    : ( Vec i ) how ( vec_with_cap [i] nt )
    : ( Vec f ) inwards ( __input_floats x sampler `IN_TANGENT` )
    : ( Vec f ) outwards ( __input_floats x sampler `OUT_TANGENT` )
    : b curves & == ( vec_len [f] inwards ) * * 2 wide nt == ( vec_len [f] outwards ) * * 2 wide nt
    = t 0
    ~ < t nt {
        : i h ?? ( vec_get [String] kinds t ) { T q → ? != 0 ( nurl_str_eq ( string_data q ) `STEP` ) 0 ? & curves != 0 ( nurl_str_eq ( string_data q ) `BEZIER` ) 2 1 F → 1 }
        ( vec_push [i] how h )
        = t + t 1
    }
    ^ @ ?DaeChannel { T @ DaeChannel { of_node of kind part times values wide how inwards outwards } }
}

@ __of_four i a → i { ^ ? < a 0 0 ? > a 3 3 a }

inline @ __cubic f a f b f c f d f s → f {
    : f r - 1.0 s
    ^ + + + * * * r r r a * * * * 3.0 r r s b * * * * 3.0 r s s c * * * s s s d
}

// What number c of the channel is at time t.
@ __value DaeChannel q f t i c → f {
    : i n ( vec_len [f] . q times )
    : ~ i lo 0
    : ~ i hi n
    ~ < + lo 1 hi {
        : i mid / + lo hi 2
        ? <= ( vec_at [f] . q times mid ) t { = lo mid } { = hi mid }
    }
    : f a ( vec_at [f] . q values + * lo . q wide c )
    ? | >= + lo 1 n <= t ( vec_at [f] . q times lo ) { ^ a } {}
    : i how ( vec_at [i] . q how lo )
    ? == how 0 { ^ a } {}
    : f b2 ( vec_at [f] . q values + * + lo 1 . q wide c )
    : f t0 ( vec_at [f] . q times lo )
    : f t1 ( vec_at [f] . q times + lo 1 )
    ? == how 1 { ^ + a * - b2 a / - t t0 - t1 t0 } {}
    : i o * 2 + * lo . q wide c
    : i i1 * 2 + * + lo 1 . q wide c
    : f x1 ( f_clamp ( vec_at [f] . q outwards o ) t0 t1 )
    : f x2 ( f_clamp ( vec_at [f] . q inwards i1 ) t0 t1 )
    : ~ f s0 0.0
    : ~ f s1 1.0
    : ~ i round 0
    ~ < round 40 {
        : f mid * 0.5 + s0 s1
        ? < ( __cubic t0 x1 x2 t1 mid ) t { = s0 mid } { = s1 mid }
        = round + round 1
    }
    ^ ( __cubic a ( vec_at [f] . q outwards + o 1 ) ( vec_at [f] . q inwards + i1 1 ) b2 * 0.5 + s0 s1 )
}

@ __by_size f a f b → i { ^ ? < a b -1 ? > a b 1 0 }

// The node's transforms at time t.
@ __local_at Dae x i node ( Vec DaeChannel ) all ( Vec i ) mine f t → Aff {
    : ~ Aff m ( aff_one )
    : ( Vec i ) steps ( _xd_children . x d node `` )
    ~ k steps {
        : i kind ( __transform_kind . x d k )
        ? > kind 0 {
            : ( Vec f ) v ( __floats x k )
            ~ < ( vec_len [f] v ) ? == kind 1 16 4 { ( vec_push [f] v 0.0 ) }
            ~ j mine {
                : DaeChannel q ( vec_at [DaeChannel] all j )
                ? == . q of k {
                    ? >= . q part 0 { ? < . q part ( vec_len [f] v ) { ( vec_put [f] v . q part ( __value q t 0 ) ) } {} } {
                        : ~ i c 0
                        ~ & < c . q wide < c ( vec_len [f] v ) { ( vec_put [f] v c ( __value q t c ) ) = c + c 1 }
                    }
                } {}
            }
            = m ( aff_mul m ( __step kind v ) )
        } {}
    }
    ^ m
}

// The times at which a node's place is worked out.
@ __moments ( Vec DaeChannel ) all ( Vec i ) mine → ( Vec f ) {
    : ( Vec f ) keys ( vec_new [f] )
    : ~ b curved F
    ~ j mine {
        : DaeChannel q ( vec_at [DaeChannel] all j )
        ( vec_extend [f] keys . q times )
        ~ h . q how { ? == h 2 { = curved T } {} }
    }
    ( sort_by [f] keys \ f a f b → i { ^ ( __by_size a b ) } )
    : ( Vec f ) out ( vec_new [f] )
    : ~ i k 0
    ~ < k ( vec_len [f] keys ) {
        : f t ( vec_at [f] keys k )
        : i n ( vec_len [f] out )
        ? == n 0 { ( vec_push [f] out t ) } {
            : f last ( vec_at [f] out - n 1 )
            ? > - t last 1.0e-7 {
                : ~ f turn 0.0
                ~ j mine {
                    : DaeChannel q ( vec_at [DaeChannel] all j )
                    ? == . q kind 3 {
                        : i c ? >= . q part 0 0 - . q wide 1
                        = turn ( f_max turn ( float_abs - ( __value q t c ) ( __value q last c ) ) )
                    } {}
                }
                : f wide ( f_min 64.0 ( float_ceil / turn 60.0 ) )
                : i between ? > wide 1.0 # i wide ? curved 8 1
                : ~ i s0 1
                ~ < s0 between { ( vec_push [f] out + last * - t last / # f s0 # f between ) = s0 + s0 1 }
                ( vec_push [f] out t )
            } {}
        }
        = k + k 1
    }
    ^ out
}

@ __still ( Vec f ) v i wide V3 rest → b {
    : ~ i k 0
    ~ < k ( vec_len [f] v ) {
        : i c % k wide
        : f o ? == c 0 . rest x ? == c 1 . rest y . rest z
        ? > ( float_abs - ( vec_at [f] v k ) o ) * 1.0e-9 + 1.0 ( float_abs o ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __animate Dae x DaeWorld w i lib inout Scene sc → v {
    ? < lib 0 { ^ } {}
    : ~ ( Vec DaeChannel ) all ( vec_new [DaeChannel] )
    : ~ ( Dict i ) nodes ( dict_new [i] )
    : ( Vec ( Vec i ) ) of_node ( vec_new [( Vec i )] )
    : ~ i k lib
    ~ < k ( _xd_end . x d lib ) {
        ? ( _xd_is . x d k `channel` ) {
            ?? ( __channel x w k ) {
                T q → {
                    : ~ String key ( string_new )
                    ( string_push_int key . q node )
                    : ~ i at ?? ( dict_get [i] nodes ( string_data key ) ) { T v → v F → -1 }
                    ? < at 0 {
                        = at ( vec_len [( Vec i )] of_node )
                        ( vec_push [( Vec i )] of_node ( vec_new [i] ) )
                        : b _s ( dict_set [i] nodes ( string_data key ) at )
                    } {}
                    ( vec_push [i] ( vec_at [( Vec i )] of_node at ) ( vec_len [DaeChannel] all ) )
                    ( vec_push [DaeChannel] all q )
                }
                F → {}
            }
        } {}
        = k + k 1
    }
    : ~ Anim an @ Anim { ( string_from `animation` ) ( vec_new [Motion] ) }
    ~ mine of_node {
        : i element . ( vec_at [DaeChannel] all ( vec_at [i] mine 0 ) ) node
        : i node ( vec_at [i] . w node_of element )
        : ( Vec f ) times ( __moments all mine )
        : ~ b steps T
        ~ j mine { ~ h . ( vec_at [DaeChannel] all j ) how { ? != h 0 { = steps F } {} } }
        : ( Vec f ) place ( vec_new [f] )
        : ( Vec f ) turn ( vec_new [f] )
        : ( Vec f ) size ( vec_new [f] )
        : ~ Quat before ( quat_one )
        ~ t times {
            : Trs r ( aff_split ( __local_at x element all mine t ) )
            ( vec_push [f] place . . r t x ) ( vec_push [f] place . . r t y ) ( vec_push [f] place . . r t z )
            : f sg ? < ( quat_dot before . r r ) 0.0 -1.0 1.0
            = before @ Quat { * sg . . r r x * sg . . r r y * sg . . r r z * sg . . r r w }
            ( vec_push [f] turn . before x ) ( vec_push [f] turn . before y ) ( vec_push [f] turn . before z ) ( vec_push [f] turn . before w )
            ( vec_push [f] size . . r s x ) ( vec_push [f] size . . r s y ) ( vec_push [f] size . . r s z )
        }
        : Between how ? steps @ Between { Step } @ Between { Linear }
        : SceneNode nd ( vec_at [SceneNode] . sc nodes node )
        ? ( __still place 3 . nd t ) {} { ( vec_push [Motion] . an motions @ Motion { node @ Moves { Place } how ( vec_clone [f] times ) place } ) }
        ( vec_push [Motion] . an motions @ Motion { node @ Moves { Turn } how ( vec_clone [f] times ) turn } )
        ? ( __still size 3 . nd s ) {} { ( vec_push [Motion] . an motions @ Motion { node @ Moves { Size } how times size } ) }
    }
    ? > ( vec_len [Motion] . an motions ) 0 { : i _a ( scene_anim sc an ) } {}
}

// ── the whole ──

@ __fail s why → !Scene String { ^ @ !Scene String { F ( model_error `Collada` why ) } }

@ dae_read ( Slice u ) b Around around → !Scene String {
    ? > ( _tx_wide b ) 0 { : ( Vec u ) v ( _tx_narrow b ) ^ ( dae_read ( slice_from_vec [u] v ) around ) } {}
    ?? ( _xm_table b ) {
        F → { ^ ( __fail `it is not XML that can be read` ) }
        T d0 → {
            : Dae x @ Dae { d0 ( _tx_tens ) ( mem_dup around ) }
            : XmDoc d . x d
            ? ( _xd_is d 0 `COLLADA` ) {} { ^ ( __fail `its first element is not COLLADA` ) }
            : ~ DaeTrouble e @ DaeTrouble { ( string_new ) }
            : ~ Scene sc ( scene_new `` )
            : i n ( vec_len [XmNode] . d nodes )
            : ( Vec i ) none ( vec_with_cap [i] n )
            : ~ i k 0
            ~ < k n { ( vec_push [i] none -1 ) = k + k 1 }
            : ~ DaeWorld w @ DaeWorld { ( vec_clone [i] none ) none ( dict_new [i] ) ( vec_new [DaeSkin] ) }
            : ~ Pics pics ( _pics_new )
            // the frame
            : i asset ( _xd_child d 0 `asset` )
            : ( Slice u ) up ( _xd_text d ( _xd_child d asset `up_axis` ) )
            : ~ i um 0
            : f u0 ( _tx_num ( _xd_attr d ( _xd_child d asset `unit` ) `meter` ) . x t um )
            : f u ? > u0 0.0 u0 1.0
            : f o - 0.0 u
            : Aff turn ? ( _tx_eq up `Z_UP` ) @ Aff { @ V3 { u 0.0 0.0 } @ V3 { 0.0 0.0 o } @ V3 { 0.0 u 0.0 } ( v3_zero ) }
            ? ( _tx_eq up `X_UP` ) @ Aff { @ V3 { 0.0 u 0.0 } @ V3 { o 0.0 0.0 } @ V3 { 0.0 0.0 u } ( v3_zero ) }
            @ Aff { @ V3 { u 0.0 0.0 } @ V3 { 0.0 u 0.0 } @ V3 { 0.0 0.0 u } ( v3_zero ) }
            : b plain & == u 1.0 ! | ( _tx_eq up `Z_UP` ) ( _tx_eq up `X_UP` )
            : i root ? plain -1 ( scene_put_as sc `Collada` ( nothing ) turn )
            : i use ( _xd_child d ( _xd_child d 0 `scene` ) `instance_visual_scene` )
            : ~ i shown ( _xd_named d ( _xd_attr d use `url` ) )
            ? < shown 0 { = shown ( _xd_child d ( _xd_child d 0 `library_visual_scenes` ) `visual_scene` ) } {}
            ? >= shown 0 {
                = . sc name ( _xm_text ( _xd_attr d shown `name` ) )
                : ( Vec i ) tops ( _xd_children d shown `node` )
                ~ q tops { ( __put_node x q root 0 w pics sc e ) }
            } {}
            ? ( __bad e ) {} { ( __tie x w sc e ) }
            ? ( __bad e ) { ^ ( __fail ( string_data . e why ) ) } {}
            ( __animate x w ( _xd_child d 0 `library_animations` ) sc )
            : String bad ( scene_problem sc )
            ? > ( string_len bad ) 0 { ^ ( __fail ( string_data bad ) ) } {}
            ^ @ !Scene String { T sc }
        }
    }
}
