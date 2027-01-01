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
// or a wide turn needs it; a value that steps while another moves gets a key just
// before it does. A light has the strength its colour has: the format has no unit
// for it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/sort.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `pics.nu`
$ `textscan.nu`
$ `budget.nu`
$ `xmlscan.nu`

// `read` are the sources read so far, each once for every use it has; `read_at`
// has, for element k used as a DAE_…, which of them it is, + 1, at 4 k + use.
: Dae { XmDoc d TxTens t Around around ( Vec DaeSource ) read ( Vec i32 ) read_at }

// What went wrong first, and what the file may still ask for.
: DaeTrouble { String why Budget ask }

@ __wrong inout DaeTrouble e s why → v { ? == 0 ( string_len . e why ) { ( string_push_str . e why why ) } {} }

inline @ __bad DaeTrouble e → b { ^ > ( string_len . e why ) 0 }

@ __take inout DaeTrouble e i n → b {
    ? ( budget_take . e ask n ) { ^ T } {}
    ( __wrong e `the same data is used so often that it unfolds to far more than the file holds` )
    ^ F
}

// ── numbers ──

@ __floats Dae x i k → ( Vec f ) {
    : ( Slice u ) t ( _xd_text . x d k )
    : ( Vec f ) out ( vec_new [f] )
    : i end ( __numbers x t out )
    ? != ( slice_byte t end ) 44 { ^ out } {}
    // a comma for the point, as a program writes it that heeds where it runs
    // bounded: one element's numbers, once more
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

// How many numbers a parameter of type `t` is: `float`, `float3`, `float4x4`.
@ __type_width ( Slice u ) t → i {
    : i n ( slice_len [u] t )
    ? ( _tx_digit ( slice_byte t - n 1 ) ) {} { ^ 1 }
    : i a - ( slice_byte t - n 1 ) 48
    ? & == ( slice_byte t - n 2 ) 120 ( _tx_digit ( slice_byte t - n 3 ) ) { ^ * a - ( slice_byte t - n 3 ) 48 } {}
    ^ a
}

// What an accessor shows of a list of `n`: from where, how far apart, how many
// rows and which columns of them. Without one it is all of the list.
: DaeWindow { i offset i stride i count ( Vec i ) columns }

@ __window Dae x i source i n → DaeWindow {
    : i acc ( _xd_child . x d ( _xd_child . x d source `technique_common` ) `accessor` )
    : ( Vec i ) columns ( vec_new [i] )
    ? < acc 0 { ( vec_push [i] columns 0 ) ^ @ DaeWindow { 0 1 n columns } } {}
    : ~ i stride ( __count_of ( _xd_attr . x d acc `stride` ) 1 )
    : ~ i offset ( __count_of ( _xd_attr . x d acc `offset` ) 0 )
    ? | == stride 0 > stride 1024 { = stride 1 } {}
    ? > offset n { = offset n } {}
    : ~ i count ( __count_of ( _xd_attr . x d acc `count` ) 0 )
    ? > count / - n offset stride { = count / - n offset stride } {}
    // (a parameter without a name is passed over, unless none has one)
    : ( Vec i ) params ( _xd_children . x d acc `param` )
    : ~ i k 0
    ~ q params {
        : i wide ( __type_width ( _xd_attr . x d q `type` ) )
        : b named > ( slice_len [u] ( _xd_attr . x d q `name` ) ) 0
        : ~ i j 0
        ~ & < j wide < k stride { ? named { ( vec_push [i] columns k ) } {} = k + k 1 = j + j 1 }
    }
    ? == 0 ( vec_len [i] columns ) {
        = k 0
        ~ < k stride { ( vec_push [i] columns k ) = k + k 1 }
    } {}
    ^ @ DaeWindow { offset stride count columns }
}

// The numbers of a source that its accessor shows, row after row.
@ __shown_floats Dae x i source → ( Vec f ) {
    : ( Vec f ) all ( __floats x ( _xd_child . x d source `float_array` ) )
    : DaeWindow w ( __window x source ( vec_len [f] all ) )
    ? & & == . w offset 0 == . w stride ( vec_len [i] . w columns ) == * . w stride . w count ( vec_len [f] all ) { ^ all } {}
    // bounded: as many numbers as the element has, which is read once for each use, or no more
    : ( Vec f ) out ( vec_with_cap [f] * . w count ( vec_len [i] . w columns ) )
    : ~ i k 0
    ~ < k . w count {
        ~ c . w columns { ( vec_push [f] out ( vec_at [f] all + + . w offset * k . w stride c ) ) }
        = k + k 1
    }
    ^ out
}

// The names of a source, as its accessor shows them.
@ __shown_words Dae x i source → ( Vec String ) {
    : ~ i list ( _xd_child . x d source `Name_array` )
    ? < list 0 { = list ( _xd_child . x d source `IDREF_array` ) } {}
    ? < list 0 { = list ( _xd_child . x d source `SIDREF_array` ) } {}
    : ( Vec String ) all ( __words ( _xd_text . x d list ) )
    : DaeWindow w ( __window x source ( vec_len [String] all ) )
    ? & & == . w offset 0 == . w stride 1 == . w count ( vec_len [String] all ) { ^ all } {}
    // (a word is one column: the first that is shown)
    // bounded: as many as the element has words
    : ( Vec String ) out ( vec_with_cap [String] . w count )
    : ~ i k 0
    // bounded: words of the file, whose window shows each once
    ~ < k . w count { ( vec_push [String] out ( string_clone ( vec_at [String] all + + . w offset * k . w stride ( vec_at [i] . w columns 0 ) ) ) ) = k + k 1 }
    ^ out
}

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

// `second`: the names of coordinates that are the second set.
@ __texture Dae x i effect i slot b srgb ( Vec String ) second inout Pics pics inout Scene sc → TexRef {
    : i t ( _xd_child . x d slot `texture` )
    ? < t 0 { ^ ( tex_none ) } {}
    : i im ( __image x effect ( _xd_attr . x d t `texture` ) )
    ? < im 0 { ^ ( tex_none ) } {}
    : i init ( _xd_child . x d im `init_from` )
    : i ref ( _xd_child . x d init `ref` )
    : ( Slice u ) address ( _xd_text . x d ? >= ref 0 ref init )
    : String plain ( _uri_plain address )
    : ~ String name ( string_trim plain )
    ? ( string_starts_with name `file://` ) { = name ( string_substr name 7 - ( string_len name ) 7 ) } {}
    ? == 0 ( string_len name ) { ^ ( tex_none ) } {}
    : ~ TexRef r ( tex_ref ( _pics_texture pics sc . x around ( string_data name ) srgb ) )
    ~ q second { ? ( slice_bytes_eq ( _xd_attr . x d t `texcoord` ) ( string_bytes q ) ) { = . r set 1 } {} }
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

// The element that says how an effect takes light; -1 for none.
@ __how Dae x i effect → i {
    : i tech ( _xd_child . x d ( _xd_child . x d effect `profile_COMMON` ) `technique` )
    : ~ i how ( _xd_child . x d tech `phong` )
    ? < how 0 { = how ( _xd_child . x d tech `blinn` ) } {}
    ? < how 0 { = how ( _xd_child . x d tech `lambert` ) } {}
    ? < how 0 { = how ( _xd_child . x d tech `constant` ) } {}
    ^ how
}

// The names that the textures of an effect have for their coordinates, each
// once.
@ __uv_names Dae x i effect → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i how ( __how x effect )
    : ( Vec i ) slots ( vec_new [i] )
    ( vec_push [i] slots ( _xd_child . x d how `diffuse` ) )
    ( vec_push [i] slots ( _xd_child . x d how `emission` ) )
    ( vec_push [i] slots ( _xd_inside . x d effect `bump` ) )
    ~ k slots {
        : ( Slice u ) name ( _xd_attr . x d ( _xd_child . x d k `texture` ) `texcoord` )
        : ~ b new > ( slice_len [u] name ) 0
        ~ q out { ? ( slice_bytes_eq ( string_bytes q ) name ) { = new F } {} }
        // bounded: three names at most
        ? new { ( vec_push [String] out ( _tx_string name ) ) } {}
    }
    ^ out
}

// An effect as a material without a name.
@ __shading Dae x i effect ( Vec String ) second inout Pics pics inout Scene sc → Material {
    : ~ Material m ( material_new `` ( v3_all 0.8 ) 0.0 0.5 )
    : i how ( __how x effect )
    = . m unlit ( _xd_is . x d ? < how 0 0 how `constant` )
    ? >= how 0 {
        : i diffuse ( _xd_child . x d how `diffuse` )
        = . m base ( __color x diffuse ( v3_all ? >= diffuse 0 1.0 0.0 ) )
        = . m base_tex ( __texture x effect diffuse T second pics sc )
        : i glow ( _xd_child . x d how `emission` )
        = . m emit ( __color x glow ( v3_zero ) )
        = . m emit_tex ( __texture x effect glow T second pics sc )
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
            // (a transparency of nothing at all is how some write a solid; a colour
            // that lets all through means it)
            ? & < alpha 1.0 | > alpha 0.0 != a 0.0 { = . m alpha ( f_max 0.0 alpha ) = . m mode @ AlphaMode { Blend } } {}
            ? & >= ( _xd_child . x d through `texture` ) 0 >= . . m base_tex tex 0 { = . m mode @ AlphaMode { Blend } } {}
        } {}
    } {}
    // what exporters add
    : i bump ( _xd_inside . x d effect `bump` )
    ? >= bump 0 {
        = . m nrm_tex ( __texture x effect bump F second pics sc )
        ? >= . . m nrm_tex tex 0 {
            = . . m nrm_tex tex ( _pics_bump pics sc . . m nrm_tex tex )
        } {}
    } {}
    : i sides ( _xd_inside . x d effect `double_sided` )
    ? >= sides 0 { = . m two_sided != 0.0 ( __one x sides 0.0 ) } {}
    ^ m
}

// ── geometry ──

// `same`: for each element the first that has its numbers; empty: not asked for.
: DaeSource { ( Vec f32 ) v i stride i offset i count ( Vec i ) same }

// `from`: which of the sources read.
: DaeInput { i what i offset i set i from }

// The two sets of coordinates that a primitive's vertices get, by the numbers
// the file has for them; -1: none.
: DaeSets { i first i second }

// Triangles of one material, with the place in the list of positions that each
// vertex has; `prim` is their element.
: DaePart { Part p i prim String symbol ( Vec i32 ) places }

: i DAE_POS 0
: i DAE_NRM 1
: i DAE_UV 2
: i DAE_COL 3

@ __source Dae x i k → DaeSource {
    : DaeSource none @ DaeSource { ( vec_new [f32] ) 1 0 0 ( vec_new [i] ) }
    ? < k 0 { ^ none } {}
    : ( Vec f ) all ( __floats x ( _xd_child . x d k `float_array` ) )
    : i n ( vec_len [f] all )
    : DaeWindow w ( __window x k n )
    : i wide ( vec_len [i] . w columns )
    // (columns are left out from anywhere in a row: what is shown is all there is)
    ? != wide . w stride {
        // bounded: as many numbers as were read at most: a source is read once for each use
        : ( Vec f32 ) few ( vec_with_cap [f32] * wide . w count )
        : ~ i r 0
        ~ < r . w count {
            ~ c . w columns { ( vec_push [f32] few # f32 ( vec_at [f] all + + . w offset * r . w stride c ) ) }
            = r + r 1
        }
        ^ @ DaeSource { few wide 0 . w count ( vec_new [i] ) }
    } {}
    // bounded: as many numbers as were read
    : ( Vec f32 ) v ( vec_with_cap [f32] n )
    ~ q all { ( vec_push [f32] v # f32 q ) }
    ^ @ DaeSource { v . w stride . w offset . w count ( vec_new [i] ) }
}

// Element k as a source of what `what` says, read once however often it is
// asked for.
@ __stored Dae x i k i what → i {
    ? < k 0 { ( vec_push [DaeSource] . x read ( __source x k ) ) ^ - ( vec_len [DaeSource] . x read ) 1 } {}
    : i had # i ( vec_at [i32] . x read_at + * 4 k what )
    ? > had 0 { ^ - had 1 } {}
    : DaeSource s0 ( __source x k )
    ? != what DAE_POS { ( __merge s0 ? == what DAE_UV 2 ? == what DAE_COL 4 3 ) } {}
    ( vec_push [DaeSource] . x read s0 )
    ( vec_put [i32] . x read_at + * 4 k what # i32 ( vec_len [DaeSource] . x read ) )
    ^ - ( vec_len [DaeSource] . x read ) 1
}

// A normal that is written once for every corner is one all the same. (A file may
// be made so that everything falls into one chain: one is given up after 64
// steps, and the element is one of its own.)
@ __merge DaeSource s i wide → v {
    : ~ i cap 64
    ~ < cap / * 3 . s count 2 { = cap * cap 2 }
    // bounded: two slots or three for each element of a source
    : ( Vec i32 ) slot ( vec_zeroed [i32] cap )
    // bounded: as many as the source has elements
    ( vec_reserve [i] . s same . s count )
    : ~ i k 0
    ~ < k . s count {
        : ~ i h 0
        : ~ i c 0
        ~ < c wide { = h ( hash_mix + * h 31 ( f64_to_bits ( __pick s k c 0.0 ) ) ) = c + c 1 }
        : ~ i first k
        : ~ i steps 0
        ~ < steps 64 {
            = h & h - cap 1
            : i at - # i ( vec_at [i32] slot h ) 1
            ? < at 0 { ( vec_put [i32] slot h # i32 + k 1 ) break } {}
            = c 0
            ~ & < c wide == ( __pick s at c 0.0 ) ( __pick s k c 0.0 ) { = c + c 1 }
            ? == c wide { = first at break } {}
            = h + h 1
            = steps + steps 1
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

// An input as it is declared; what it names is not read yet. Every set of
// coordinates has a number of its own: one that says none, or one that is taken,
// gets the lowest that is free.
: DaeSaid { i what i offset i set i source }

// What reading them takes: each VERTEX stands for all that its element says.
@ __said_weight Dae x i prim → i {
    : ( Vec i ) all ( _xd_children . x d prim `input` )
    : ~ i n * 64 ( vec_len [i] all )
    ~ k all {
        ? ( _tx_eq ( _xd_attr . x d k `semantic` ) `VERTEX` ) {
            : i source ( _xd_named . x d ( _xd_attr . x d k `source` ) )
            ? >= source 0 { = n + n * 64 - ( _xd_end . x d source ) source } {}
        } {}
    }
    ^ n
}

@ __said Dae x i prim → ( Vec DaeSaid ) {
    : ( Vec DaeSaid ) out ( vec_new [DaeSaid] )
    : ( Vec i ) all ( _xd_children . x d prim `input` )
    ~ k all {
        : i offset ( __count_of ( _xd_attr . x d k `offset` ) 0 )
        : i set ( __count_of ( _xd_attr . x d k `set` ) -1 )
        : ( Slice u ) t ( _xd_attr . x d k `semantic` )
        : i source ( _xd_named . x d ( _xd_attr . x d k `source` ) )
        ? & ( _tx_eq t `VERTEX` ) >= source 0 {
            : ( Vec i ) inner ( _xd_children . x d source `input` )
            ~ q inner { ( vec_push [DaeSaid] out @ DaeSaid { ( __meaning ( _xd_attr . x d q `semantic` ) ) offset -1 ( _xd_named . x d ( _xd_attr . x d q `source` ) ) } ) }
        } { ( vec_push [DaeSaid] out @ DaeSaid { ( __meaning t ) offset set source } ) }
    }
    ^ ( __numbered out )
}

@ __numbered ( Vec DaeSaid ) all → ( Vec DaeSaid ) {
    : i n ( vec_len [DaeSaid] all )
    // (numbers past as many as there are inputs are in nobody's way)
    // bounded: one for each input
    : ( Vec b ) taken ( vec_zeroed [b] + 1 n )
    // bounded: one for each input
    : ( Vec DaeSaid ) out ( vec_with_cap [DaeSaid] n )
    : ( Vec i ) without ( vec_new [i] )
    ~ q all {
        ? == . q what DAE_UV {
            ? | < . q set 0 & <= . q set n ( vec_at [b] taken ? > . q set n 0 . q set ) { ( vec_push [i] without ( vec_len [DaeSaid] out ) ) } { ? <= . q set n { ( vec_put [b] taken . q set T ) } {} }
        } {}
        ( vec_push [DaeSaid] out q )
    }
    : ~ i free 0
    ~ k without {
        ~ ( vec_at [b] taken free ) { = free + free 1 }
        ( vec_put [b] taken free T )
        : DaeSaid q ( vec_at [DaeSaid] out k )
        ( vec_put [DaeSaid] out k @ DaeSaid { . q what . q offset free . q source } )
    }
    ^ out
}

// The first input that means `what`, of set `set` where that is not -1; -1 for
// none.
@ __input ( Vec DaeSaid ) all i what i set → i {
    : ~ i k 0
    ~ q all {
        ? & == . q what what | == set -1 == . q set set { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// Which sets of coordinates a primitive's vertices get: the two of the lowest
// numbers, unless its material's textures ask for others that are there; of
// those, the first two that are asked for, the lower one first. (`asked` may have
// a -1 where a texture asks for none.)
@ __sets ( Vec DaeSaid ) all ( Vec i ) asked → DaeSets {
    : ~ i a -1
    : ~ i b2 -1
    ~ q all {
        ? & == . q what DAE_UV | < a 0 < . q set a { = b2 a = a . q set } ? & & == . q what DAE_UV > . q set a | < b2 0 < . q set b2 { = b2 . q set } {}
    }
    : ~ i p -1
    : ~ i q2 -1
    ~ n asked {
        ? & >= n 0 >= ( __input all DAE_UV n ) 0 { ? < p 0 { = p n } ? & < q2 0 != n p { = q2 n } {} } {}
    }
    ? < p 0 {} ? < q2 0 { ? | == p a == p b2 {} { = b2 p } } {
        = a ? < p q2 p q2
        = b2 ? < p q2 q2 p
    }
    ^ @ DaeSets { a b2 }
}

// What makes the vertices of a primitive: its inputs, of each kind one at most
// (-1: none). `role` says of each number of a row whose it is: the number of the
// one input that goes by it, -2 where several do, -1 where none does.
: DaeMaker { ( Vec DaeInput ) inputs i pos i nrm i uv i uv1 i col ( Dict i ) seen ( Vec i ) row ( Vec i ) role }

@ __maker Dae x ( Vec DaeSaid ) all DaeSets sets → DaeMaker {
    : ( Vec DaeInput ) inputs ( vec_new [DaeInput] )
    : ~ i width 0
    ~ q all { ? >= . q offset width { = width + . q offset 1 } {} }
    // bounded: 64 at most: more numbers in a corner are refused
    : ( Vec i ) role ( vec_with_cap [i] width )
    : ~ i c 0
    ~ < c width { ( vec_push [i] role -1 ) = c + c 1 }
    : ( Vec i ) which ( vec_new [i] )
    ( vec_push [i] which ( __input all DAE_POS -1 ) )
    ( vec_push [i] which ( __input all DAE_NRM -1 ) )
    ( vec_push [i] which ? >= . sets first 0 ( __input all DAE_UV . sets first ) -1 )
    ( vec_push [i] which ? >= . sets second 0 ( __input all DAE_UV . sets second ) -1 )
    ( vec_push [i] which ( __input all DAE_COL -1 ) )
    : ( Vec i ) at ( vec_new [i] )
    ~ k which {
        ? < k 0 { ( vec_push [i] at -1 ) } {
            : DaeSaid q ( vec_at [DaeSaid] all k )
            : i me ( vec_len [DaeInput] inputs )
            ( vec_push [i] at me )
            ( vec_push [DaeInput] inputs @ DaeInput { . q what . q offset . q set ( __stored x . q source . q what ) } )
            ( vec_put [i] role . q offset ? == ( vec_at [i] role . q offset ) -1 me -2 )
        }
    }
    // bounded: 64 at most
    ^ @ DaeMaker { inputs ( vec_at [i] at 0 ) ( vec_at [i] at 1 ) ( vec_at [i] at 2 ) ( vec_at [i] at 3 ) ( vec_at [i] at 4 ) ( dict_new [i] ) ( vec_zeroed [i] width ) role }
}

// The vertex that the numbers in `row` make.
@ __vertex Dae x DaeMaker m inout DaePart out → i {
    // (a number that nobody goes by makes no difference; what is written twice
    // in a source is one)
    : ~ i c0 0
    ~ < c0 ( vec_len [i] . m row ) {
        : i who ( vec_at [i] . m role c0 )
        ? == who -1 { ( vec_put [i] . m row c0 0 ) } ? >= who 0 {
            ?? ( vec_get [i] . ( vec_at [DaeSource] . x read . ( vec_at [DaeInput] . m inputs who ) from ) same ( vec_at [i] . m row c0 ) ) { T v → { ( vec_put [i] . m row c0 v ) } F → {} }
        } {}
        = c0 + c0 1
    }
    : ~ String key ( string_new )
    ~ v . m row { ( string_push_int key v ) ( string_push_char key 32 ) }
    ?? ( dict_get [i] . m seen ( string_data key ) ) { T v → { ^ v } F → {} }
    : i n ( part_vertices . out p )
    : b _s ( dict_set [i] . m seen ( string_data key ) n )
    : DaeInput ip ( vec_at [DaeInput] . m inputs . m pos )
    : i kp ( vec_at [i] . m row . ip offset )
    ( push3 . . out p pos ( __three x ip kp ) )
    ( vec_push [i32] . out places # i32 kp )
    ? >= . m nrm 0 {
        : DaeInput q ( vec_at [DaeInput] . m inputs . m nrm )
        ( push3 . . out p nrm ( __three x q ( vec_at [i] . m row . q offset ) ) )
    } {}
    ? >= . m uv 0 { ( __push_uv x m . m uv . . out p uv ) } {}
    ? >= . m uv1 0 { ( __push_uv x m . m uv1 . . out p uv1 ) } {}
    ? >= . m col 0 {
        : DaeInput q ( vec_at [DaeInput] . m inputs . m col )
        : i k ( vec_at [i] . m row . q offset )
        : DaeSource s0 ( vec_at [DaeSource] . x read . q from )
        : ~ i c 0
        ~ < c 4 { ( vec_push [f32] . . out p col # f32 ( __pick s0 k c 1.0 ) ) = c + c 1 }
    } {}
    ^ n
}

@ __three Dae x DaeInput q i k → V3 {
    : DaeSource s0 ( vec_at [DaeSource] . x read . q from )
    ^ @ V3 { ( __pick s0 k 0 0.0 ) ( __pick s0 k 1 0.0 ) ( __pick s0 k 2 0.0 ) }
}

@ __push_uv Dae x DaeMaker m i input ( Vec f32 ) uv → v {
    : DaeInput q ( vec_at [DaeInput] . m inputs input )
    : i k ( vec_at [i] . m row . q offset )
    : DaeSource s0 ( vec_at [DaeSource] . x read . q from )
    ( push2 uv ( __pick s0 k 0 0.0 ) - 1.0 ( __pick s0 k 1 0.0 ) )
}

// The corners of one face, `count` of them (-1: all there are), as vertices.
@ __corners Dae x ( Slice u ) t inout i at i count DaeMaker m inout DaePart out ( Vec i ) into inout DaeTrouble e → v {
    : i places . ( vec_at [DaeSource] . x read . ( vec_at [DaeInput] . m inputs . m pos ) from ) count
    ( vec_clear [i] into )
    : ~ i k 0
    ~ | < count 0 < k count {
        : ~ i c 0
        ~ < c ( vec_len [i] . m row ) {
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
        ( vec_push [i] into ( __vertex x m out ) )
        = k + k 1
    }
}

@ __tri inout DaePart out i a i b2 i c → v { ( vec_push [u32] . . out p idx # u32 a ) ( vec_push [u32] . . out p idx # u32 b2 ) ( vec_push [u32] . . out p idx # u32 c ) }

@ __polygon inout DaePart out ( Vec i ) corners ( Vec i ) cut → v {
    : i n ( vec_len [i] corners )
    ? < n 3 { ^ } {}
    ? == n 3 { ( __tri out ( vec_at [i] corners 0 ) ( vec_at [i] corners 1 ) ( vec_at [i] corners 2 ) ) ^ } {}
    // bounded: the corners of one polygon
    : ( Vec V3 ) line ( vec_with_cap [V3] n )
    ~ v corners { ( vec_push [V3] line ( at3 . . out p pos v ) ) }
    ( vec_clear [i] cut )
    ( _polygon_cut line cut )
    ~ k cut { ( vec_push [u32] . . out p idx # u32 ( vec_at [i] corners k ) ) }
}

// A polygon with holes: its outline, and each hole's corners.
@ __with_holes Dae x i ph DaeMaker m inout DaePart out ( Vec i ) corners inout DaeTrouble e → v {
    : ( Vec i ) all ( vec_new [i] )
    : ( Vec i ) from ( vec_new [i] )
    : ( Vec i ) rings ( vec_new [i] )
    ( vec_push [i] rings ( _xd_child . x d ph `p` ) )
    ( vec_extend [i] rings ( _xd_children . x d ph `h` ) )
    ~ q rings {
        : ~ i at 0
        ( __corners x ( _xd_text . x d q ) at -1 m out corners e )
        ? ( __bad e ) { ^ } {}
        ( vec_push [i] from ( vec_len [i] all ) )
        ( vec_extend [i] all corners )
    }
    ( vec_push [i] from ( vec_len [i] all ) )
    // bounded: the corners of one polygon
    : ( Vec V3 ) line ( vec_with_cap [V3] ( vec_len [i] all ) )
    ~ v all { ( vec_push [V3] line ( at3 . . out p pos v ) ) }
    : ( Vec i ) cut ( vec_new [i] )
    ? ( _polygon_holes line from cut ) {} { ( __wrong e `a polygon of too many holes` ) ^ }
    ~ k cut { ( vec_push [u32] . . out p idx # u32 ( vec_at [i] all k ) ) }
}

@ __primitive Dae x i k ( Vec i ) asked inout DaeTrouble e → ?DaePart {
    : XmDoc d . x d
    : i kind ? ( _xd_is d k `triangles` ) 1 ? ( _xd_is d k `polylist` ) 2 ? ( _xd_is d k `polygons` ) 3 ? ( _xd_is d k `tristrips` ) 4 ? ( _xd_is d k `trifans` ) 5 0
    ? == kind 0 { ^ @ ?DaePart { F } } {}
    ? ( __take e + ( __said_weight x k ) ( slice_len [u] ( _xd_attr d k `material` ) ) ) {} { ^ @ ?DaePart { F } }
    : ( Vec DaeSaid ) said ( __said x k )
    ~ q said { ? >= . q offset 64 { ( __wrong e `a corner of too many numbers` ) ^ @ ?DaePart { F } } {} }
    ? < ( __input said DAE_POS -1 ) 0 { ^ @ ?DaePart { F } } {}
    : DaeMaker m ( __maker x said ( __sets said asked ) )
    // bounded: asked for with the primitive's weight
    : ~ DaePart out @ DaePart { ( part_new -1 ) k ( _tx_string ( _xd_attr d k `material` ) ) ( vec_new [i32] ) }
    : ( Vec i ) corners ( vec_new [i] )
    : ( Vec i ) cut ( vec_new [i] )
    ? == kind 1 {
        : ( Vec i ) lists ( _xd_children d k `p` )
        ~ q lists {
            : ( Slice u ) t ( _xd_text d q )
            : ~ i at 0
            ( _tx_space t at )
            ~ & < at ( slice_len [u] t ) ! ( __bad e ) {
                ( __corners x t at 3 m out corners e )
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
            ( __corners x t at n m out corners e )
            ? ( __bad e ) {} { ( __polygon out corners cut ) }
        }
    } {
        : ( Vec i ) lists ( _xd_children d k `` )
        ~ q0 lists {
            ? & ( _xd_is d q0 `ph` ) ! ( __bad e ) { ( __with_holes x q0 m out corners e ) } {}
            : i q ? ( _xd_is d q0 `p` ) q0 -1
            ? & >= q 0 ! ( __bad e ) {
                : ( Slice u ) t ( _xd_text d q )
                : ~ i at 0
                ( __corners x t at -1 m out corners e )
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
    ? ( __take e + * 48 ( part_vertices . out p ) * 4 ( vec_len [u32] . . out p idx ) ) {} { ^ @ ?DaePart { F } }
    ^ @ ?DaePart { T out }
}

// Geometry k as `use` shows it.
@ __geometry Dae x ( Dict i ) binds i k inout DaeWorld w inout DaeTrouble e → ( Vec DaePart ) {
    : ( Vec DaePart ) out ( vec_new [DaePart] )
    : ~ i mesh ( _xd_child . x d k `mesh` )
    ? < mesh 0 { = mesh ( _xd_child . x d k `convex_mesh` ) } {}
    : ( Vec i ) all ( _xd_children . x d mesh `` )
    ~ q all {
        ? ( __bad e ) { ^ out } {}
        : i asked ( __asked x binds ( _xd_attr . x d q `material` ) w )
        // bounded: the sets that one material asks for
        : ( Vec i ) sets ? < asked 0 ( vec_new [i] ) ( vec_clone [i] ( vec_at [( Vec i )] . w asks asked ) )
        ?? ( __primitive x q sets e ) { T p → { ( vec_push [DaePart] out p ) } F → {} }
    }
    ^ out
}

// ── what bends a geometry ──

// Joints by the names the file gives them, to be found when all nodes are made; `names`:
// which list of the world's `joints`.
// `still`: after them comes one that never moves.
// `at`: the node of the scene that wears it, or the one above that.
: DaeSkin { i skin i names ( Vec i ) roots b still i at }

@ __words ( Slice u ) t → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i at 0
    ~ T {
        ( _tx_space t at )
        : ( Slice u ) w ( _tx_word t at )
        ? == 0 ( slice_len [u] w ) { ^ out } {}
        // bounded: words of the file
        ( vec_push [String] out ( _tx_string w ) )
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

// Four joints for every place of the geometry, those that weigh most. `still`: is
// one of them the shape as it was bound?
@ __weigh Dae x i skin i nj ( Vec DaePart ) parts inout Skin out inout b still inout DaeTrouble e → v {
    : XmDoc d . x d
    : i jo ( _xd_child d skin `joints` )
    // (its places are kept, once for every time it is worn)
    ? ( __take e * 48 nj ) {} { ^ }
    : ( Vec f ) shape ( __floats x ( _xd_child d skin `bind_shape_matrix` ) )
    : Aff bs ? >= ( vec_len [f] shape ) 16 ( __matrix shape 0 ) ( aff_one )
    : ( Vec f ) inv ( __shown_floats x ( __source_of x jo `INV_BIND_MATRIX` ) )
    : ~ i j 0
    ~ < j nj {
        : Aff m ( aff_mul ? >= ( vec_len [f] inv ) * 16 + j 1 ( __matrix inv * 16 j ) ( aff_one ) bs )
        ( push3 . out bind . m x ) ( push3 . out bind . m y ) ( push3 . out bind . m z ) ( push3 . out bind . m t )
        = j + j 1
    }
    : i vw ( _xd_child d skin `vertex_weights` )
    : ( Vec f ) weights ( __shown_floats x ( __source_of x vw `WEIGHT` ) )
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
                ? == w0 at { ( __wrong e `a skin with fewer weights than it says` ) ^ } {}
                ? == c oj { = vj v } {}
                ? == c ow { = vwt ( __nth weights v 0.0 ) } {}
                = c + c 1
            }
            // (joint -1 is the shape as it was bound: the one after all others)
            ? == vj -1 { = vj nj } {}
            ? & & >= vj 0 <= vj nj > vwt 0.0 {
                ? == vj nj { = still T } {}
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
    ? still { ( push3 . out bind . bs x ) ( push3 . out bind . bs y ) ( push3 . out bind . bs z ) ( push3 . out bind . bs t ) } {}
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
}

// The positions of the geometry of element k, as they are listed: which of the
// sources read.
@ __positions Dae x i k → i {
    : i verts ( _xd_child . x d ( _xd_child . x d k `mesh` ) `vertices` )
    ^ ( __stored x ( __source_of x verts `POSITION` ) DAE_POS )
}

@ __morphs Dae x i morph i base ( Vec DaePart ) parts ( Vec f ) weights inout DaeTrouble e → v {
    : XmDoc d . x d
    : i tg ( _xd_child d morph `targets` )
    : ( Vec String ) names ( __shown_words x ( __source_of x tg `MORPH_TARGET` ) )
    : ( Vec f ) w ( __shown_floats x ( __source_of x tg `MORPH_WEIGHT` ) )
    : b relative ( _tx_eq ( _xd_attr d morph `method` ) `RELATIVE` )
    : i at0 ( __positions x base )
    : ~ i k 0
    ~ name names {
        : i g ( _xd_named d ( string_bytes name ) )
        ? & >= g 0 < k 1024 {
            : i at1 ( __positions x g )
            : DaeSource p0 ( vec_at [DaeSource] . x read at0 )
            : DaeSource p1 ( vec_at [DaeSource] . x read at1 )
            ~ p parts {
                ? ( __take e + ( _tx_name_room ( string_len name ) ) * 12 ( vec_len [i32] . p places ) ) {} { ^ }
                // bounded: asked for on the line above
                : Morph m @ Morph { ( _tx_name ( string_bytes name ) ) ( vec_new [f32] ) ( vec_new [f32] ) }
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
    ( Vec i ) node_of  // the scene's first node of each element, -1 for none
    ( Vec i ) twin  // for each node of the scene the next one of its element, -1
    ( Vec i ) last  // the scene's last node of each element
    ( Vec i ) made  // the scene's material, camera or light of each element
    ( Dict i ) looks  // a material that reads a second set of coordinates, and
    //                   the first one made of each effect
    ( Vec i ) effect_of  // the effect of each material, -2: not looked for yet
    ( Vec i ) names_at  // where the names of an effect's coordinates are in
    ( Vec ( Vec String ) ) names  // … this, + 1
    ( Vec i ) asks_at  // where the sets that a binding asks for are in
    ( Vec ( Vec i ) ) asks  // … this, + 1: one for each of the names, -1 for none
    ( Dict i ) meshes  // a geometry with its materials, once; -1: nothing to show
    ( Dict i ) worn  // which of `skins` a geometry was made with
    ( Vec DaeSkin ) skins
    ( Vec ( Vec String ) ) joints  // the names of each list of joints that a skin names, once
    ( Dict i ) joints_of  // which of them
    ( Vec i ) weight  // what it costs to read each source or sampler once, -1:
    //                   not looked at yet
    i root  // the node above all others, -1 for none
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

// What binds each symbol in an instance of a geometry.
@ __bindings Dae x i use → ( Dict i ) {
    : ( Dict i ) out ( dict_new [i] )
    : ( Vec i ) all ( __binders x use )
    ~ k all {
        ? >= ( _xd_named . x d ( _xd_attr . x d k `target` ) ) 0 {
            : ( Slice u ) symbol ( _xd_attr . x d k `symbol` )
            ? < ( _dict_find [i] out symbol ) 0 { : b _s ( dict_set_bytes [i] out symbol k ) } {}
        } {}
    }
    ^ out
}

@ __binders Dae x i use → ( Vec i ) {
    ^ ( _xd_children . x d ( _xd_child . x d ( _xd_child . x d use `bind_material` ) `technique_common` ) `instance_material` )
}

// The material that `symbol` means, -1 for none. (Some name the material
// itself.)
@ __meant Dae x ( Dict i ) binds ( Slice u ) symbol → i {
    : i to ?? ( dict_get_bytes [i] binds symbol ) { T k → ( _xd_named . x d ( _xd_attr . x d k `target` ) ) F → ( _xd_named . x d symbol ) }
    ^ ? & >= to 0 ( _xd_is . x d ? < to 0 0 to `material` ) to -1
}

@ __effect Dae x i material inout DaeWorld w → i {
    : i had ( vec_at [i] . w effect_of material )
    ? != had -2 { ^ had } {}
    : i k ( _xd_named . x d ( _xd_attr . x d ( _xd_child . x d material `instance_effect` ) `url` ) )
    ( vec_put [i] . w effect_of material k )
    ^ k
}

// The sets of coordinates that the textures of `symbol`'s material ask for, in
// the order of its effect's names for them: which of . w asks; -1 for none.
@ __asked Dae x ( Dict i ) binds ( Slice u ) symbol inout DaeWorld w → i {
    : i by ?? ( dict_get_bytes [i] binds symbol ) { T k → k F → -1 }
    ? < by 0 { ^ -1 } {}
    : i had ( vec_at [i] . w asks_at by )
    ? > had 0 { ^ - had 1 } {}
    : i to ( __meant x binds symbol )
    : i effect ? < to 0 -1 ( __effect x to w )
    ? < effect 0 { ^ -1 } {}
    ? == 0 ( vec_at [i] . w names_at effect ) {
        ( vec_push [( Vec String )] . w names ( __uv_names x effect ) )
        ( vec_put [i] . w names_at effect ( vec_len [( Vec String )] . w names ) )
    } {}
    : ( Vec i ) all ( _xd_children . x d by `bind_vertex_input` )
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec String ) names ( vec_at [( Vec String )] . w names - ( vec_at [i] . w names_at effect ) 1 )
    ~ name names {
        : ~ i set -1
        ~ k all {
            ? & & < set 0 ( slice_bytes_eq ( _xd_attr . x d k `semantic` ) ( string_bytes name ) ) ( _tx_eq ( _xd_attr . x d k `input_semantic` ) `TEXCOORD` ) { = set ( __count_of ( _xd_attr . x d k `input_set` ) 0 ) } {}
        }
        ( vec_push [i] out set )
    }
    ( vec_push [( Vec i )] . w asks out )
    ( vec_put [i] . w asks_at by ( vec_len [( Vec i )] . w asks ) )
    ^ - ( vec_len [( Vec i )] . w asks ) 1
}

// The material of primitive `prim`, whose symbol is `symbol`.
@ __bound Dae x ( Dict i ) binds i prim ( Slice u ) symbol inout DaeWorld w inout Pics pics inout Scene sc → i {
    : i to ( __meant x binds symbol )
    ? < to 0 { ^ -1 } {}
    // the names under which its textures ask for the second set
    : ( Vec String ) second ( vec_new [String] )
    : i asked ( __asked x binds symbol w )
    : i effect ( __effect x to w )
    ? >= asked 0 {
        : ( Vec i ) asks ( vec_at [( Vec i )] . w asks asked )
        : DaeSets sets ( __sets ( __said x prim ) asks )
        : ~ i j 0
        ~ n asks {
            // bounded: a name that the instance has to write out to ask for it
            ? & >= n 0 == n . sets second { ( vec_push [String] second ( string_clone ( vec_at [String] ( vec_at [( Vec String )] . w names - ( vec_at [i] . w names_at effect ) 1 ) j ) ) ) } {}
            = j + j 1
        }
    } {}
    ? == 0 ( vec_len [String] second ) {
        : i had ( vec_at [i] . w made to )
        ? >= had 0 { ^ had } {}
    } {}
    : ~ String look ( string_new )
    ~ q second { ( string_push_char look 10 ) ( string_append look q ) }
    : ~ String key ( string_new )
    ( string_push_int key to ) ( string_append key look )
    ?? ( dict_get [i] . w looks ( string_data key ) ) { T v → { ^ v } F → {} }
    // (an effect is worked out once, however many materials are made of it)
    : ~ String first ( string_from `effect ` )
    ( string_push_int first effect ) ( string_append first look )
    : i had ?? ( dict_get [i] . w looks ( string_data first ) ) { T v → v F → -1 }
    // bounded: one for each material of the file and each way it is asked for, which an instance writes out
    : ~ Material m ? >= had 0 ( mem_dup ( vec_at [Material] . sc materials had ) ) ( __shading x effect second pics sc )
    // bounded: one for each such material
    : ~ String name ( _tx_name ( _xd_attr . x d to `name` ) )
    // bounded: one for each such material
    ? == 0 ( string_len name ) { = name ( _tx_name ( _xd_attr . x d to `id` ) ) } {}
    = . m name name
    : i k ( scene_material sc m )
    ? < had 0 { : b _f ( dict_set [i] . w looks ( string_data first ) k ) } {}
    ? == 0 ( vec_len [String] second ) { ( vec_put [i] . w made to k ) } { : b _s ( dict_set [i] . w looks ( string_data key ) k ) }
    ^ k
}

// The mesh that `use`, an instance of a geometry or a controller, shows.
: DaeShown { i mesh i skin }

@ __shown Dae x i use inout DaeWorld w inout Pics pics inout Scene sc inout DaeTrouble e → DaeShown {
    : XmDoc d . x d
    : DaeShown none @ DaeShown { -1 -1 }
    // (the node that shows it is the next to be made)
    : i at_node ( vec_len [SceneNode] . sc nodes )
    : i first ( _xd_named d ( _xd_attr d use `url` ) )
    ? < first 0 { ^ none } {}
    // what an instance shows is told by what it says: which, and what is bound
    : ( Vec i ) binders ( __binders x use )
    : ~ String key ( string_new )
    ( string_push_int key first )
    ~ q binders {
        // bounded: what one instance says, to look it up
        ( string_push_char key 10 ) ( string_append key ( _tx_string ( _xd_attr d q `symbol` ) ) )
        // bounded: what one instance says, to look it up
        ( string_push_char key 10 ) ( string_append key ( _tx_string ( _xd_attr d q `target` ) ) )
        : ( Vec i ) inputs ( _xd_children d q `bind_vertex_input` )
        ~ z inputs {
            // bounded: what one instance says, to look it up
            ( string_push_char key 9 ) ( string_append key ( _tx_string ( _xd_attr d z `semantic` ) ) )
            // bounded: what one instance says, to look it up
            ( string_push_char key 9 ) ( string_append key ( _tx_string ( _xd_attr d z `input_semantic` ) ) )
            // bounded: what one instance says, to look it up
            ( string_push_char key 9 ) ( string_append key ( _tx_string ( _xd_attr d z `input_set` ) ) )
        }
    }
    : ?i known ( dict_get [i] . w meshes ( string_data key ) )
    : i mesh0 ?? known { T v → v F → -2 }
    ? == mesh0 -1 { ^ none } {}
    : ~ i mesh ? < mesh0 0 -1 mesh0
    ? & >= mesh 0 ! ( dict_has [i] . w worn ( string_data key ) ) { ^ @ DaeShown { mesh -1 } } {}
    : ( Vec i ) roots ( vec_new [i] )
    : ( Vec i ) sks ( _xd_children d use `skeleton` )
    ~ q sks { : i r ( _xd_named d ( _xd_text d q ) ) ? >= r 0 { ( vec_push [i] roots r ) } {} }
    ? >= mesh 0 {
        // the same once more, on a skeleton of its own
        ?? ( dict_get [i] . w worn ( string_data key ) ) {
            T k → {
                // bounded: its roots are written in the instance, its names are shared
                : DaeSkin was ( mem_dup ( vec_at [DaeSkin] . w skins k ) )
                // bounded: asked for just below, one at a time
                : Skin again ( mem_dup ( vec_at [Skin] . sc skins . was skin ) )
                ? ( __take e + * 4 ( vec_len [f32] . again bind ) 64 ) {} { ^ none }
                : i sk ( scene_skin sc again )
                ( vec_push [DaeSkin] . w skins @ DaeSkin { sk . was names roots . was still at_node } )
                ^ @ DaeShown { mesh sk }
            }
            F → {}
        }
    } {}
    : b _n ( dict_set [i] . w meshes ( string_data key ) -1 )
    // controllers one on another, down to the geometry
    : ~ i skin -1
    : ~ i morph -1
    : ~ i at first
    : ~ i hops 0
    ~ & >= at 0 ( _xd_is d at `controller` ) {
        ? > hops 8 { ( __wrong e `controllers one on another without end` ) ^ none } {}
        : i s0 ( _xd_child d at `skin` )
        : i m0 ( _xd_child d at `morph` )
        ? >= s0 0 { ? < skin 0 { = skin s0 } {} = at ( _xd_named d ( _xd_attr d s0 `source` ) ) } { = morph m0 = at ( _xd_named d ( _xd_attr d m0 `source` ) ) }
        = hops + hops 1
    }
    ? < at 0 { ^ none } {}
    ? ( _xd_is d at `geometry` ) {} { ^ none }
    : ( Dict i ) binds ( __bindings x use )
    : ( Vec DaePart ) parts ( __geometry x binds at w e )
    ? ( __bad e ) { ^ none } {}
    // bounded: one for each way a geometry is shown, which an instance writes out
    : ~ String name ( _tx_name ( _xd_attr d at `name` ) )
    // bounded: one for each way a geometry is shown, which an instance writes out
    ? == 0 ( string_len name ) { = name ( _tx_name ( _xd_attr d at `id` ) ) } {}
    : ~ Mesh m ( mesh_new ( string_data name ) )
    ? >= morph 0 { ( __morphs x morph at parts . m weights e ) ? ( __bad e ) { ^ none } {} } {}
    : ~ i sk -1
    ? >= skin 0 {
        // bounded: one name for each skin, which has asked for more
        : ~ Skin made @ Skin { ( string_clone name ) ( vec_new [i] ) ( vec_new [f32] ) -1 }
        : ~ b still F
        // (skins that name one list of joints share it)
        : i said ( __source_of x ( _xd_child d skin `joints` ) `JOINT` )
        : ~ String which ( string_new )
        ( string_push_int which said )
        : ?i had ( dict_get [i] . w joints_of ( string_data which ) )
        : i names ?? had { T k → k F → ( vec_len [( Vec String )] . w joints ) }
        ? == names ( vec_len [( Vec String )] . w joints ) {
            ( vec_push [( Vec String )] . w joints ( __shown_words x said ) )
            : b _j ( dict_set [i] . w joints_of ( string_data which ) names )
        } {}
        ( __weigh x skin ( vec_len [String] ( vec_at [( Vec String )] . w joints names ) ) parts made still e )
        ? ( __bad e ) { ^ none } {}
        = sk ( scene_skin sc made )
        : b _w ( dict_set [i] . w worn ( string_data key ) ( vec_len [DaeSkin] . w skins ) )
        ( vec_push [DaeSkin] . w skins @ DaeSkin { sk names roots still at_node } )
    } {}
    ? < mesh 0 {
        ~ p parts {
            // bounded: one at a time, of a part that was asked for
            : ~ Part q ( mem_dup . p p )
            = . q material ( __bound x binds . p prim ( string_bytes . p symbol ) w pics sc )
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
    // bounded: one for each camera of the file
    : ~ String name ( _tx_name ( _xd_attr d k `name` ) )
    // bounded: one for each camera of the file
    ? == 0 ( string_len name ) { = name ( _tx_name ( _xd_attr d k `id` ) ) } {}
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
    // bounded: one for each light of the file
    : ~ String name ( _tx_name ( _xd_attr d k `name` ) )
    // bounded: one for each light of the file
    ? == 0 ( string_len name ) { = name ( _tx_name ( _xd_attr d k `id` ) ) } {}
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

// More nodes than this no file unfolds to.
: i DAE_MOST 200000
: s DAE_TOO_MANY `its nodes unfold to more than 200000`

@ __put_node Dae x i k i parent i depth inout DaeWorld w inout Pics pics inout Scene sc inout DaeTrouble e → v {
    ? ( __bad e ) { ^ } {}
    ? > depth 200 { ( __wrong e `nodes more than 200 deep, or that stand for themselves` ) ^ } {}
    ? > ( vec_len [SceneNode] . sc nodes ) DAE_MOST { ( __wrong e DAE_TOO_MANY ) ^ } {}
    : XmDoc d . x d
    // bounded: asked for just below
    : ~ String name ( _tx_name ( _xd_attr d k `name` ) )
    // bounded: asked for just below
    ? == 0 ( string_len name ) { = name ( _tx_name ( _xd_attr d k `id` ) ) } {}
    : ( Vec i ) all ( _xd_children d k `` )
    // (a node that others stand for is gone through each time, and has its name each time)
    ? ( __take e + ( _tx_name_room ( string_len name ) ) * 64 ( vec_len [i] all ) ) {} { ^ }
    // where it is
    : ~ Aff m ( aff_one )
    : ~ i steps 0
    ~ q all {
        : i kind ( __transform_kind d q )
        ? > kind 0 {
            : ( Vec f ) v ( __floats x q )
            ? ( __take e * 8 ( vec_len [f] v ) ) {} { ^ }
            = m ( aff_mul m ( __step kind v ) )
            = steps + steps 1
        } {}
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
    ~ < ( vec_len [i] . w twin ) me { ( vec_push [i] . w twin -1 ) }
    ( vec_push [i] . w twin -1 )
    ? < ( vec_at [i] . w node_of k ) 0 { ( vec_put [i] . w node_of k me ) } { ( vec_put [i] . w twin ( vec_at [i] . w last k ) me ) }
    ( vec_put [i] . w last k me )
    ~ s0 more {
        : ~ What also ( nothing )
        = . also mesh . s0 mesh
        = . also skin . s0 skin
        ? > ( vec_len [SceneNode] . sc nodes ) DAE_MOST { ( __wrong e DAE_TOO_MANY ) ^ } {}
        ? ( __take e ( _tx_name_room ( string_len name ) ) ) {} { ^ }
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

// A node of the file that is instanced stands in the scene many times. `all` has
// the scene's nodes of element k from `from` k on, in the order they were made:
// a node, then all that hangs under it, up to its `ends`. Empty where nothing
// stands twice.
: DaeRigs { ( Vec i ) from ( Vec i ) all ( Vec i ) ends ( Vec i ) up }

@ __rigs DaeWorld w Scene sc → DaeRigs {
    : DaeRigs o @ DaeRigs { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) }
    : ~ b twice F
    ~ t . w twin { ? >= t 0 { = twice T break } {} }
    ? twice {} { ^ o }
    ~ first . w node_of {
        ( vec_push [i] . o from ( vec_len [i] . o all ) )
        : ~ i at first
        ~ >= at 0 { ( vec_push [i] . o all at ) = at ( vec_at [i] . w twin at ) }
    }
    ( vec_push [i] . o from ( vec_len [i] . o all ) )
    : ~ i k 0
    ~ n . sc nodes { = k + k 1 ( vec_push [i] . o up . n parent ) ( vec_push [i] . o ends k ) }
    ~ > k 0 {
        = k - k 1
        : i up ( vec_at [i] . o up k )
        ? & >= up 0 < ( vec_at [i] . o ends ? < up 0 0 up ) ( vec_at [i] . o ends k ) { ( vec_put [i] . o ends up ( vec_at [i] . o ends k ) ) } {}
    }
    ^ o
}

// The first of all[lo, hi) that is not before `at`.
@ __not_before ( Vec i ) all i lo i hi i at → i {
    : ~ i a lo
    : ~ i z hi
    ~ < a z {
        : i mid / + a z 2
        ? < ( vec_at [i] all mid ) at { = a + mid 1 } { = z mid }
    }
    ^ a
}

// The scene's node of `element` for a mesh worn at node `at`: under the nearest
// node above it that has one below it; -1 for none.
@ __nearest DaeRigs o DaeWorld w i element i at → i {
    ? < element 0 { ^ -1 } {}
    : i first ( vec_at [i] . w node_of element )
    ? == 0 ( vec_len [i] . o from ) { ^ first } {}
    : i lo ( vec_at [i] . o from element )
    : i hi ( vec_at [i] . o from + element 1 )
    ? < - hi lo 2 { ^ first } {}
    : i next ( __not_before . o all lo hi at )
    : ~ i a at
    ~ >= a 0 {
        ? | & < next hi < ( vec_at [i] . o all ? < next hi next lo ) ( vec_at [i] . o ends a ) & > next lo >= ( vec_at [i] . o all ? > next lo - next 1 lo ) a {
            ^ ( vec_at [i] . o all ( __not_before . o all lo hi a ) )
        } {}
        = a ( vec_at [i] . o up a )
    }
    ^ first
}

// The scene's node of a joint for a skin worn at `at`: under the skeleton that the
// skin names, of its instances the nearest; of several skeletons that have it, the
// one that is nearest, too; where none has it, the nearest of all.
@ __joint_node DaeRigs o DaeWorld w ( Vec i ) roots i element i at → i {
    : i n ( __nearest o w element at )
    ? | == 0 ( vec_len [i] . o from ) < n 0 { ^ n } {}
    : i lo ( vec_at [i] . o from element )
    : i hi ( vec_at [i] . o from + element 1 )
    ? < - hi lo 2 { ^ n } {}
    : ( Vec i ) found ( vec_new [i] )
    ~ r roots {
        : i top ( __nearest o w r at )
        ? >= top 0 {
            : i end ( vec_at [i] . o ends top )
            ? & >= n top < n end { ^ n } {}
            : i k ( __not_before . o all lo hi top )
            ? & < k hi < ( vec_at [i] . o all ? < k hi k lo ) end { ( vec_push [i] found ( vec_at [i] . o all k ) ) } {}
        } {}
    }
    ? == 0 ( vec_len [i] found ) { ^ n } {}
    : ~ i a at
    ~ >= a 0 {
        ~ f0 found { ? & >= f0 a < f0 ( vec_at [i] . o ends a ) { ^ f0 } {} }
        = a ( vec_at [i] . o up a )
    }
    ^ ( vec_at [i] found 0 )
}

// The nodes under element r by their sids, in `under` as `r sid`; F: there is no room for
// so many names.
@ __index Dae x DaeWorld w i r ( Dict i ) under inout DaeTrouble e → b {
    : ~ i k r
    ~ < k ( _xd_end . x d r ) {
        : ( Slice u ) sid ( _xd_attr . x d k `sid` )
        ? & >= ( vec_at [i] . w node_of k ) 0 > ( slice_len [u] sid ) 0 {
            ? ( __take e + 48 ( slice_len [u] sid ) ) {} { ^ F }
            : ~ String key ( string_new )
            // bounded: asked for just now
            ( string_push_int key r ) ( string_push_char key 32 ) ( string_append key ( _tx_string sid ) )
            ? ( dict_has [i] under ( string_data key ) ) {} { : b _s ( dict_set [i] under ( string_data key ) k ) }
        } {}
        = k + k 1
    }
    ^ T
}

// The element of the node called `name`: by its sid under one of the roots (where those are
// `indexed`), or by its id anywhere.
@ __joint Dae x DaeWorld w String name ( Vec i ) roots b indexed ( Dict i ) under → i {
    : XmDoc d . x d
    ? indexed { ~ r roots {
            : ~ String key ( string_new )
            ( string_push_int key r ) ( string_push_char key 32 ) ( string_append key name )
            ?? ( dict_get [i] under ( string_data key ) ) { T n → { ^ n } F → {} }
        } } {}
    : i id ( _xd_named d ( string_bytes name ) )
    ? >= id 0 { ? >= ( vec_at [i] . w node_of id ) 0 { ^ id } {} } {}
    ^ -1
}

@ __tie Dae x DaeWorld w inout Scene sc inout DaeTrouble e → v {
    // sids of all nodes, for those that no root leads to
    : ~ ( Dict i ) sids ( dict_new [i] )
    ? > ( vec_len [DaeSkin] . w skins ) 0 {
        : ~ i k 0
        ~ < k ( vec_len [i] . w node_of ) {
            ? >= ( vec_at [i] . w node_of k ) 0 {
                : ( Slice u ) sid ( _xd_attr . x d k `sid` )
                ? & > ( slice_len [u] sid ) 0 < ( _dict_find [i] sids sid ) 0 { : b _s ( dict_set_bytes [i] sids sid k ) } {}
            } {}
            = k + k 1
        }
    } {}
    : DaeRigs rigs ( __rigs w sc )
    // (where the shapes stay as they were bound: in the file's own frame)
    : ~ i still -1
    : ( Dict i ) under ( dict_new [i] )
    // bounded: one for each element of the file
    : ( Vec b ) indexed ( vec_zeroed [b] ( vec_len [i] . w node_of ) )
    ~ q . w skins {
        : Skin s0 ( vec_at [Skin] . sc skins . q skin )
        // under more than a few roots each name is looked for in all of them
        : ( Vec String ) names ( vec_at [( Vec String )] . w joints . q names )
        : b few < * ( vec_len [i] . q roots ) ( vec_len [String] names ) 20000
        ? few {
            ~ r . q roots {
                ? ( vec_at [b] indexed r ) {} {
                    ( vec_put [b] indexed r T )
                    ? ( __take e * 8 - ( _xd_end . x d r ) r ) {} { ^ }
                    ? ( __index x w r under e ) {} { ^ }
                }
            }
        } {}
        // (…but not where the joints stand many times: which one is meant is not known then)
        ? | few | == 0 ( vec_len [i] . rigs from ) == 0 ( vec_len [i] . q roots ) {} { ( __wrong e `a skin of too many skeletons and joints` ) ^ }
        ? ( __take e * 8 ( vec_len [String] names ) ) {} { ^ }
        ~ name names {
            : ~ i n ( __joint x w name . q roots few under )
            ? < n 0 { = n ?? ( dict_get [i] sids ( string_data name ) ) { T v → v F → -1 } } {}
            ? < n 0 { ( __wrong e `a skin names a joint that is not there` ) ^ } {}
            ( vec_push [i] . s0 joints ( __joint_node rigs w . q roots n . q at ) )
        }
        ? . q still {
            ? < still 0 { = still ( scene_node sc ( scene_node_new `bind shape` . w root ( nothing ) ) ) } {}
            ( vec_push [i] . s0 joints still )
        } {}
    }
}

// ── animations ──

// `part`: which number of the transform `of` it moves, -1 for all of them.
// `how`: 0 steps, 1 straight, 2 Bézier.
: DaeChannel { i node i of i kind i part ( Vec f ) times ( Vec f ) values i wide ( Vec i ) how ( Vec f ) inwards ( Vec f ) outwards }

@ __input_floats Dae x i sampler s what → ( Vec f ) { ^ ( __shown_floats x ( __source_of x sampler what ) ) }

// What it costs to read a source or a sampler: the bytes of its text, and as
// much for each element in it.
@ __weight Dae x DaeWorld w i source → i {
    ? < source 0 { ^ 0 } {}
    : i had ( vec_at [i] . w weight source )
    ? >= had 0 { ^ had } {}
    : ~ i n * 8 - ( _xd_end . x d source ) source
    : ~ i k + source 1
    ~ < k ( _xd_end . x d source ) {
        // (its list, not what the accessor has in it)
        ? == . ( vec_at [XmNode] . . x d nodes k ) up source { = n + n ( slice_len [u] ( _xd_text . x d k ) ) } {}
        = k + k 1
    }
    ( vec_put [i] . w weight source n )
    ^ n
}

// A sampler's lists are read anew for every channel that names it, so each time
// they count.
@ __channel Dae x DaeWorld w i k inout DaeTrouble e → ?DaeChannel {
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
    ? ( __take e * 8 ( vec_len [i] all ) ) {} { ^ none }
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
    ? ( __take e ( __weight x w sampler ) ) {} { ^ none }
    : ( Vec i ) inputs ( _xd_children d sampler `input` )
    : ~ i said 0
    ~ q inputs { = said + said + 2 ( __weight x w ( _xd_named d ( _xd_attr d q `source` ) ) ) }
    ? ( __take e * 4 said ) {} { ^ none }
    : ( Vec f ) times ( __input_floats x sampler `INPUT` )
    : ( Vec f ) values ( __input_floats x sampler `OUTPUT` )
    : i nt ( vec_len [f] times )
    ? == nt 0 { ^ none } {}
    : i wide / ( vec_len [f] values ) nt
    ? | == wide 0 > wide 16 { ^ none } {}
    : ~ i t 1
    ~ < t nt { ? < ( vec_at [f] times t ) ( vec_at [f] times - t 1 ) { ^ none } {} = t + t 1 }
    : ( Vec String ) kinds ( __shown_words x ( __source_of x sampler `INTERPOLATION` ) )
    // bounded: as many as the sampler has times, whose weight was asked for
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

// One of a node's transforms as it stands in the file.
: DaeStep { i element i kind ( Vec f ) v }

@ __steps_of Dae x i node → ( Vec DaeStep ) {
    : ( Vec DaeStep ) out ( vec_new [DaeStep] )
    : ( Vec i ) all ( _xd_children . x d node `` )
    ~ k all {
        : i kind ( __transform_kind . x d k )
        ? > kind 0 {
            : ( Vec f ) v ( __floats x k )
            ~ < ( vec_len [f] v ) ? == kind 1 16 4 { ( vec_push [f] v 0.0 ) }
            ( vec_push [DaeStep] out @ DaeStep { k kind v } )
        } {}
    }
    ^ out
}

// The node's transforms at time t.
@ __local_at ( Vec DaeStep ) steps ( Vec DaeChannel ) all ( Vec i ) mine f t → Aff {
    : ~ Aff m ( aff_one )
    ~ s0 steps {
        // bounded: sixteen numbers, a temporary
        : ( Vec f ) v ( vec_clone [f] . s0 v )
        ~ j mine {
            : DaeChannel q ( vec_at [DaeChannel] all j )
            ? == . q of . s0 element {
                ? >= . q part 0 { ? < . q part ( vec_len [f] v ) { ( vec_put [f] v . q part ( __value q t 0 ) ) } {} } {
                    : ~ i c 0
                    ~ & < c . q wide < c ( vec_len [f] v ) { ( vec_put [f] v c ( __value q t c ) ) = c + c 1 }
                }
            } {}
        }
        = m ( aff_mul m ( __step . s0 kind v ) )
    }
    ^ m
}

// Does the channel step to a new value at t?
@ __jumps DaeChannel q f t → b {
    : i n ( vec_len [f] . q times )
    : ~ i lo -1
    : ~ i hi n
    ~ < + lo 1 hi {
        : i mid / + lo hi 2
        ? < ( vec_at [f] . q times mid ) t { = lo mid } { = hi mid }
    }
    ? | | < lo 0 >= hi n != ( vec_at [i] . q how lo ) 0 { ^ F } {}
    ^ <= - ( vec_at [f] . q times hi ) t 1.0e-7
}

// The last time before t that a 32-bit float can say.
@ __before f t → f {
    : f32 x # f32 t
    ? < # f x t { ^ # f x } {}
    : i bits ( f32_to_bits x )
    ? == & bits 0x7FFFFFFF 0 { ^ -1.0e-9 } {}
    ^ # f ( bits_to_f32 ? < # f x 0.0 + bits 1 - bits 1 )
}

// The times at which a node's place is worked out. `steps`: every one of its
// channels only steps.
@ __moments ( Vec DaeChannel ) all ( Vec i ) mine b steps → ( Vec f ) {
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
                // the end of the way there: t, or just before what steps at t
                : ~ b jumps F
                ? steps {} { ~ j mine { ? ( __jumps ( vec_at [DaeChannel] all j ) t ) { = jumps T } {} } }
                : ~ f to t
                ? jumps { = to ( __before t ) ? > to last {} { = to t } } {}
                : ~ f turn 0.0
                ~ j mine {
                    : DaeChannel q ( vec_at [DaeChannel] all j )
                    ? == . q kind 3 {
                        : i c ? >= . q part 0 0 - . q wide 1
                        = turn ( f_max turn ( float_abs - ( __value q to c ) ( __value q last c ) ) )
                    } {}
                }
                : f wide ( f_min 64.0 ( float_ceil / turn 60.0 ) )
                : i between ? steps 1 ? > wide 1.0 # i wide ? curved 8 1
                : ~ i s0 1
                ~ < s0 between { ( vec_push [f] out + last * - to last / # f s0 # f between ) = s0 + s0 1 }
                ? != to t { ( vec_push [f] out to ) } {}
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

@ __animate Dae x DaeWorld w i lib inout Scene sc inout DaeTrouble e → v {
    ? < lib 0 { ^ } {}
    : ~ ( Vec DaeChannel ) all ( vec_new [DaeChannel] )
    : ~ ( Dict i ) nodes ( dict_new [i] )
    : ( Vec ( Vec i ) ) of_node ( vec_new [( Vec i )] )
    : ~ i k lib
    ~ < k ( _xd_end . x d lib ) {
        ? ( _xd_is . x d k `channel` ) {
            ?? ( __channel x w k e ) {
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
                F → { ? ( __bad e ) { ^ } {} }
            }
        } {}
        = k + k 1
    }
    : ~ Anim an @ Anim { ( string_from `animation` ) ( vec_new [Motion] ) }
    ~ mine of_node {
        : i element . ( vec_at [DaeChannel] all ( vec_at [i] mine 0 ) ) node
        : i node ( vec_at [i] . w node_of element )
        : ~ b steps T
        : ~ i keys 0
        ~ j mine {
            : DaeChannel q ( vec_at [DaeChannel] all j )
            = keys + keys ( vec_len [f] . q times )
            ~ h . q how { ? != h 0 { = steps F } {} }
        }
        : i many ( vec_len [i] mine )
        ? ( __take e * * 4 keys many ) {} { ^ }
        : ( Vec f ) times ( __moments all mine steps )
        : ( Vec DaeStep ) parts ( __steps_of x element )
        ? ( __take e * * 4 ( vec_len [f] times ) + many ( vec_len [DaeStep] parts ) ) {} { ^ }
        : ( Vec f ) place ( vec_new [f] )
        : ( Vec f ) turn ( vec_new [f] )
        : ( Vec f ) size ( vec_new [f] )
        : ~ Quat before ( quat_one )
        ~ t times {
            : Trs r ( aff_split ( __local_at parts all mine t ) )
            ( vec_push [f] place . . r t x ) ( vec_push [f] place . . r t y ) ( vec_push [f] place . . r t z )
            : f sg ? < ( quat_dot before . r r ) 0.0 -1.0 1.0
            = before @ Quat { * sg . . r r x * sg . . r r y * sg . . r r z * sg . . r r w }
            ( vec_push [f] turn . before x ) ( vec_push [f] turn . before y ) ( vec_push [f] turn . before z ) ( vec_push [f] turn . before w )
            ( vec_push [f] size . . r s x ) ( vec_push [f] size . . r s y ) ( vec_push [f] size . . r s z )
        }
        : Between how ? steps @ Between { Step } @ Between { Linear }
        : SceneNode nd ( vec_at [SceneNode] . sc nodes node )
        : b goes ! ( __still place 3 . nd t )
        : b grows ! ( __still size 3 . nd s )
        // every node that stands for the element moves so
        : ~ i at node
        ~ >= at 0 {
            ? ( __take e * * 8 ( vec_len [f] times ) + 5 + ? goes 4 0 ? grows 4 0 ) {} { ^ }
            // bounded: asked for just now
            ? goes { ( vec_push [Motion] . an motions @ Motion { at @ Moves { Place } how ( vec_clone [f] times ) ( vec_clone [f] place ) } ) } {}
            // bounded: asked for just now
            ( vec_push [Motion] . an motions @ Motion { at @ Moves { Turn } how ( vec_clone [f] times ) ( vec_clone [f] turn ) } )
            // bounded: asked for just now
            ? grows { ( vec_push [Motion] . an motions @ Motion { at @ Moves { Size } how ( vec_clone [f] times ) ( vec_clone [f] size ) } ) } {}
            = at ( vec_at [i] . w twin at )
        }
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
            : i held ( vec_len [XmNode] . d0 nodes )
            // bounded: four numbers for each element of the file
            : Dae x @ Dae { d0 ( _tx_tens ) ( mem_dup around ) ( vec_new [DaeSource] ) ( vec_zeroed [i32] * 4 held ) }
            : XmDoc d . x d
            ? ( _xd_is d 0 `COLLADA` ) {} { ^ ( __fail `its first element is not COLLADA` ) }
            : ~ DaeTrouble e @ DaeTrouble { ( string_new ) ( budget_new ( slice_len [u] b ) ) }
            : ~ Scene sc ( scene_new `` )
            : i n ( vec_len [XmNode] . d nodes )
            // bounded: one for each element of the file
            : ( Vec i ) none ( vec_with_cap [i] n )
            : ~ i k 0
            // bounded: one for each element of the file
            : ( Vec i ) unlooked ( vec_with_cap [i] n )
            ~ < k n { ( vec_push [i] none -1 ) ( vec_push [i] unlooked -2 ) = k + k 1 }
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
            // bounded: one for each element of the file, some ten times
            : ~ DaeWorld w @ DaeWorld { ( vec_clone [i] none ) ( vec_new [i] ) ( vec_clone [i] none ) none ( dict_new [i] ) unlooked ( vec_zeroed [i] n ) ( vec_new [( Vec String )] ) ( vec_zeroed [i] n ) ( vec_new [( Vec i )] ) ( dict_new [i] ) ( dict_new [i] ) ( vec_new [DaeSkin] ) ( vec_new [( Vec String )] ) ( dict_new [i] ) ( vec_clone [i] none ) root }
            : i use ( _xd_child d ( _xd_child d 0 `scene` ) `instance_visual_scene` )
            : ~ i shown ( _xd_named d ( _xd_attr d use `url` ) )
            ? < shown 0 { = shown ( _xd_child d ( _xd_child d 0 `library_visual_scenes` ) `visual_scene` ) } {}
            ? >= shown 0 {
                // bounded: one name
                = . sc name ( _tx_name ( _xd_attr d shown `name` ) )
                : ( Vec i ) tops ( _xd_children d shown `node` )
                ~ q tops { ( __put_node x q root 0 w pics sc e ) }
            } {}
            ? ( __bad e ) {} { ( __tie x w sc e ) }
            ? ( __bad e ) { ^ ( __fail ( string_data . e why ) ) } {}
            ( __animate x w ( _xd_child d 0 `library_animations` ) sc e )
            ? ( __bad e ) { ^ ( __fail ( string_data . e why ) ) } {}
            : String bad ( scene_problem sc )
            ? > ( string_len bad ) 0 { ^ ( __fail ( string_data bad ) ) } {}
            ^ @ !Scene String { T sc }
        }
    }
}
