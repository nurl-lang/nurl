// model3d/obj.nu — Wavefront OBJ, read.
//
//   ( obj_read bytes around ) → ! Scene String
//
// Every object (`o`) or group (`g`) is a mesh with a node of its own, and has a
// part for each material. Faces of any number of corners; numbers of corners
// may count back from the last one. A colour after a vertex is sRGB, as it is
// written by those who write it. Where a face names no normals its smoothing
// group makes them: rounded within a group, flat where smoothing is off; a part
// with no normals and no groups has none.
//
// Lines, curves and surfaces are passed over. Lengths are the file's: it does
// not say what they are in.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `textscan.nu`
$ `mtl.nu`

// Vertices of a part as they are named: place, coordinate and normal, each a
// number from 0 on. No coordinate: -1. No normal: -1, or -2 - s where
// smoothing group s makes it.
: ObjPart { i mesh i material ( Vec i32 ) named ( Vec u32 ) idx }

// A vertex made of a place: which, and the next one made of the same place.
: ObjSeen { i32 uv i32 nrm i32 part i32 is i32 next }

: ObjIn {
    ( Vec f32 ) pos
    ( Vec f32 ) col
    ( Vec f32 ) uv
    ( Vec f32 ) nrm
    ( Vec i32 ) head  // of each place, the last vertex made of it, or -1
    ( Vec ObjSeen ) seen
    ( Vec ObjPart ) parts
    ( Vec String ) meshes
    ( Vec i32 ) points
    ( Vec b ) lines  // one, where there are any
}

// How many lines begin with `v`, `vt` and `vn`.
: ObjCounts { i v i vt i vn }

@ __count ( Slice u ) b → ObjCounts {
    : ~ ObjCounts c @ ObjCounts { 0 0 0 }
    : i n ( slice_len [u] b )
    : ~ i at 0
    ~ < at n {
        ( _tx_blank b at )
        ? == ( slice_byte b at ) 118 {
            : i d ( slice_byte b + at 1 )
            ? | == d 32 == d 9 { = . c v + . c v 1 } ? == d 116 { = . c vt + . c vt 1 } ? == d 110 { = . c vn + . c vn 1 } {}
        } {}
        = at ( _tx_next_line b at )
    }
    ^ c
}

// The vertex of part `part` that is named so, made where there is none yet.
inline @ __vertex ( Vec i32 ) head ( Vec ObjSeen ) seen ( Vec i32 ) named i part i v i t i n → i {
    ~ <= ( vec_len [i32] head ) v { ( vec_push [i32] head # i32 -1 ) }
    : i first # i ( vec_at [i32] head v )
    : ~ i at first
    ~ >= at 0 {
        : ObjSeen s ( vec_at [ObjSeen] seen at )
        ? & & == # i . s uv t == # i . s nrm n == # i . s part part { ^ # i . s is } {}
        = at # i . s next
    }
    : i is / ( vec_len [i32] named ) 3
    ( vec_push [i32] named # i32 v ) ( vec_push [i32] named # i32 t ) ( vec_push [i32] named # i32 n )
    ( vec_put [i32] head v # i32 ( vec_len [ObjSeen] seen ) )
    ( vec_push [ObjSeen] seen @ ObjSeen { # i32 t # i32 n # i32 part # i32 is # i32 first } )
    ^ is
}

@ __at_line ( Slice u ) b i at s why → String {
    : ~ String w ( string_from `line ` )
    ( string_push_int w + 1 ( slice_count_byte ( slice_window [u] b 0 ? > at ( slice_len [u] b ) ( slice_len [u] b ) at ) 10 ) )
    ( string_push_str w `: ` ) ( string_push_str w why )
    ^ ( model_error `OBJ` ( string_data w ) )
}

@ obj_read ( Slice u ) bytes Around around → !Scene String {
    ? > ( _tx_wide bytes ) 0 { : ( Vec u ) v ( _tx_narrow bytes ) ^ ( obj_read ( slice_from_vec [u] v ) around ) } {}
    : ObjIn o @ ObjIn { ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [i32] ) ( vec_new [ObjSeen] ) ( vec_new [ObjPart] ) ( vec_new [String] ) ( vec_new [i32] ) ( vec_new [b] ) }
    : ~ Scene sc ( scene_new `` )
    : String why ( __lines bytes around o sc )
    ? > ( string_len why ) 0 { ^ @ !Scene String { F why } } {}
    ( __build o sc )
    ^ @ !Scene String { T sc }
}

// A mesh's name in the file: object and group.
@ __key String object String group → String {
    : ~ String k ( string_clone object )
    ( string_push_char k 10 ) ( string_append k group )
    ^ k
}

@ __lines ( Slice u ) b Around around ObjIn o inout Scene sc → String {
    : TxTens ten ( _tx_tens )
    : i n ( slice_len [u] b )
    : ~ ObjCounts all @ ObjCounts { -1 0 0 }  // counted when a face is ahead of its vertices
    : ~ ( Dict i ) mats ( dict_new [i] )
    : ~ ( Dict i ) meshes ( dict_new [i] )
    : ~ ( HashMap i i ) parts ( map_new [i i] )
    : ~ String object ( string_new )
    : ~ String group ( string_new )
    : ~ i material -1
    : ~ i mesh -1
    : ~ i part -1
    : ~ i smooth 0
    : ~ ( Vec i ) corners ( vec_new [i] )
    : ~ ( Vec i ) cut ( vec_new [i] )
    : ~ i at ? & & == ( slice_byte b 0 ) 239 == ( slice_byte b 1 ) 187 == ( slice_byte b 2 ) 191 3 0
    ~ < at n {
        ( _tx_blank b at )
        : i c ( slice_byte b at )
        : i d ( slice_byte b + at 1 )
        ? & == c 118 | == d 32 == d 9 {
            = at + at 2
            : f x ( _tx_num b ten at )
            : f y ( _tx_num b ten at )
            : f z ( _tx_num b ten at )
            ? == z z {} { ^ ( __at_line b at `a vertex is three numbers` ) }
            ( vec_push [f32] . o pos # f32 x ) ( vec_push [f32] . o pos # f32 y ) ( vec_push [f32] . o pos # f32 z )
            ( _tx_blank b at )
            ? >= ( slice_byte b at ) 43 { ( __colour b ten at o ) } {}
        } ? & == c 118 == d 116 {
            = at + at 2
            : f x ( _tx_num b ten at )
            ? == x x {} { ^ ( __at_line b at `a texture coordinate is one to three numbers` ) }
            : f y0 ( _tx_num b ten at )
            : f y ? == y0 y0 y0 0.0
            ( vec_push [f32] . o uv # f32 x ) ( vec_push [f32] . o uv # f32 - 1.0 y )
        } ? & == c 118 == d 110 {
            = at + at 2
            : f x ( _tx_num b ten at )
            : f y ( _tx_num b ten at )
            : f z ( _tx_num b ten at )
            // (`nan` is written for the normals of faces without a surface)
            ( vec_push [f32] . o nrm # f32 ? == x x x 0.0 ) ( vec_push [f32] . o nrm # f32 ? == y y y 0.0 ) ( vec_push [f32] . o nrm # f32 ? == z z z 0.0 )
        } ? & == c 102 | == d 32 == d 9 {
            = at + at 2
            ? < part 0 {
                ? < mesh 0 {
                    : String key ( __key object group )
                    : ?i had ( dict_get [i] meshes ( string_data key ) )
                    = mesh ?? had { T v → v F → -1 }
                    ? < mesh 0 {
                        = mesh ( vec_len [String] . o meshes )
                        ( vec_push [String] . o meshes ( string_clone ? > ( string_len group ) 0 group object ) )
                        : b _s ( dict_set [i] meshes ( string_data key ) mesh )
                    } {}
                } {}
                : i key + << mesh 32 + material 1
                = part ?? ( map_get [i i] parts key \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
                ? < part 0 {
                    = part ( vec_len [ObjPart] . o parts )
                    ( vec_push [ObjPart] . o parts @ ObjPart { mesh material ( vec_new [i32] ) ( vec_new [u32] ) } )
                    : ?i _s ( map_set [i i] parts key part \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } )
                } {}
            } {}
            : ObjPart p ( vec_at [ObjPart] . o parts part )
            : i none ? > smooth 0 - -2 smooth -1
            : ~ i nv / ( vec_len [f32] . o pos ) 3
            : ~ i nt / ( vec_len [f32] . o uv ) 2
            : ~ i nn / ( vec_len [f32] . o nrm ) 3
            ? >= . all v 0 { = nv . all v = nt . all vt = nn . all vn } {}
            : ~ i count 0
            : ~ i a 0
            : ~ i z 0
            ~ T {
                : i from at
                : i v0 ( _tx_int b at )
                ? == v0 0 {
                    // the end of the line, or a line that goes on
                    ? & == ( slice_byte b at ) 92 <= ( slice_byte b + at 1 ) 13 { = at ( _tx_next_line b at ) continue } {}
                    ? > ( slice_byte b at ) 32 { ? != ( slice_byte b at ) 35 { ^ ( __at_line b at `a face's corner that is no number of a vertex` ) } {} } {}
                    break
                } {}
                : ~ i t0 0
                : ~ i n0 0
                ? == ( slice_byte b at ) 47 {
                    = at + at 1
                    ? > ( slice_byte b at ) 32 { = t0 ( _tx_int b at ) } {}
                    ? == ( slice_byte b at ) 47 {
                        = at + at 1
                        ? > ( slice_byte b at ) 32 { = n0 ( _tx_int b at ) } {}
                    } {}
                } {}
                ? & | | > v0 nv > t0 nt > n0 nn < . all v 0 {
                    = all ( __count b )
                    = nv . all v = nt . all vt = nn . all vn
                } {}
                : i v ? < v0 0 + / ( vec_len [f32] . o pos ) 3 v0 - v0 1
                : i t ? < t0 0 + / ( vec_len [f32] . o uv ) 2 t0 - t0 1
                : i m ? == n0 0 none ? < n0 0 + / ( vec_len [f32] . o nrm ) 3 n0 - n0 1
                ? | | | < v 0 >= v nv | < t -1 >= t nt | & < m 0 != n0 0 >= m nn { ^ ( __at_line b from `a face names a vertex that is not there` ) } {}
                : i is ( __vertex . o head . o seen . p named part v ? == t0 0 -1 t m )
                ? < count 2 {
                    ? == count 0 { = a is } { = z is }
                } ? == count 2 {
                    ( vec_push [u32] . p idx # u32 a ) ( vec_push [u32] . p idx # u32 z ) ( vec_push [u32] . p idx # u32 is )
                    ? > ( vec_len [i] corners ) 0 { ( vec_clear [i] corners ) } {}
                } {
                    ? == count 3 {
                        : i back - ( vec_len [u32] . p idx ) 3
                        ( vec_push [i] corners # i ( vec_at [u32] . p idx back ) )
                        ( vec_push [i] corners # i ( vec_at [u32] . p idx + back 1 ) )
                        ( vec_push [i] corners # i ( vec_at [u32] . p idx + back 2 ) )
                    } {}
                    ( vec_push [i] corners is )
                }
                = count + count 1
            }
            ? > count 3 {
                : b _t ( vec_truncate [u32] . p idx - ( vec_len [u32] . p idx ) 3 )
                ( __cut . o pos p corners cut )
            } {}
        } ? & == c 117 ( _tx_is b at `usemtl` ) {
            = at + at 6
            : String name ( _tx_string ( _tx_rest b at ) )
            = material ?? ( dict_get [i] mats ( string_data name ) ) { T v → v F → -1 }
            ? & < material 0 > ( string_len name ) 0 {
                // one that no library has
                = material ( scene_material sc ( material_new ( string_data name ) ( v3_all 0.8 ) 0.0 0.5 ) )
                : b _s ( dict_set [i] mats ( string_data name ) material )
            } {}
            = part -1
            continue
        } ? & == c 109 ( _tx_is b at `mtllib` ) {
            = at + at 6
            : ( Slice u ) names ( _tx_rest b at )
            ( __libraries names around sc mats )
            continue
        } ? & | == c 111 == c 103 <= d 32 {
            = at + at 1
            : String name ( _tx_string ( _tx_rest b at ) )
            ? == c 111 { = object name = group ( string_new ) } { = group name }
            = mesh -1
            = part -1
            continue
        } ? & == c 115 | == d 32 == d 9 {
            = at + at 2
            // (`off` is no number: 0)
            = smooth ( _tx_int b at )
            ? | < smooth 0 > smooth 1073741824 { = smooth 1073741824 } {}
        } ? & == c 112 | == d 32 == d 9 {
            = at + at 2
            ~ T {
                : i v0 ( _tx_int b at )
                ? == v0 0 { break } {}
                : i nv / ( vec_len [f32] . o pos ) 3
                : i v ? < v0 0 + nv v0 - v0 1
                ? | < v 0 >= v nv { ^ ( __at_line b at `a point names a vertex that is not there` ) } {}
                ( vec_push [i32] . o points # i32 v )
            }
        } ? & == c 108 | == d 32 == d 9 { ? == 0 ( vec_len [b] . o lines ) { ( vec_push [b] . o lines T ) } {} } {}
        = at ( _tx_next_line b at )
    }
    ? > ( vec_len [f32] . o pos ) 6000000000 { ^ ( model_error `OBJ` `more vertices than can be numbered` ) } {}
    ^ ( string_new )
}

// What follows a vertex's place: a weight, which says nothing about a point, or
// a colour, or both.
@ __colour ( Slice u ) b TxTens ten inout i at ObjIn o → v {
    : f a ( _tx_num b ten at )
    : f g ( _tx_num b ten at )
    : f c ( _tx_num b ten at )
    ? == c c {} { ^ }
    : f more ( _tx_num b ten at )
    : V3 rgb ? == more more @ V3 { g c more } @ V3 { a g c }
    // white for those before it that have none
    : i n / ( vec_len [f32] . o pos ) 3
    ~ < ( vec_len [f32] . o col ) * 4 - n 1 { ( vec_push [f32] . o col # f32 1.0 ) }
    ( push3 . o col @ V3 { ( srgb_to_linear . rgb x ) ( srgb_to_linear . rgb y ) ( srgb_to_linear . rgb z ) } )
    ( vec_push [f32] . o col # f32 1.0 )
}

@ __place ( Vec f32 ) pos i v → V3 { ^ ? < * 3 v ( vec_len [f32] pos ) ( at3 pos v ) ( v3_zero ) }

// The corners of a face as triangles.
@ __cut ( Vec f32 ) pos ObjPart p ( Vec i ) corners ( Vec i ) cut → v {
    : i n ( vec_len [i] corners )
    ? == n 4 {
        : V3 a ( __place pos # i ( vec_at [i32] . p named * 3 ( vec_at [i] corners 0 ) ) )
        : V3 b2 ( __place pos # i ( vec_at [i32] . p named * 3 ( vec_at [i] corners 1 ) ) )
        : V3 c ( __place pos # i ( vec_at [i32] . p named * 3 ( vec_at [i] corners 2 ) ) )
        : V3 d ( __place pos # i ( vec_at [i32] . p named * 3 ( vec_at [i] corners 3 ) ) )
        // cut from the first corner, unless one of the other two turns inwards
        : V3 l ( v3_cross ( v3_sub b2 a ) ( v3_sub c a ) )
        : V3 r ( v3_cross ( v3_sub c a ) ( v3_sub d a ) )
        : i k ? < ( v3_dot l r ) 0.0 1 0
        : ~ i q 0
        ~ < q 2 {
            ( vec_push [u32] . p idx # u32 ( vec_at [i] corners k ) )
            ( vec_push [u32] . p idx # u32 ( vec_at [i] corners + + k q 1 ) )
            ( vec_push [u32] . p idx # u32 ( vec_at [i] corners & + + k q 2 3 ) )
            = q + q 1
        }
        ^
    } {}
    : ( Vec V3 ) line ( vec_with_cap [V3] n )
    ~ k corners { ( vec_push [V3] line ( __place pos # i ( vec_at [i32] . p named * 3 k ) ) ) }
    ( vec_clear [i] cut )
    ( _polygon_cut line cut )
    ~ k cut { ( vec_push [u32] . p idx # u32 ( vec_at [i] corners k ) ) }
}

// Libraries of materials: one name, which may have blanks in it, or several.
@ __libraries ( Slice u ) names Around around inout Scene sc inout ( Dict i ) mats → v {
    : String whole ( _tx_string names )
    ?? ( around_open around ( string_data whole ) ) {
        T v → { ( _mtl_read ( slice_from_vec [u] v ) around sc mats ) ^ }
        F → {}
    }
    : ~ i at 0
    ~ < at ( slice_len [u] names ) {
        : ( Slice u ) w ( _tx_word names at )
        ? == ( slice_len [u] w ) 0 { break } {}
        : String one ( _tx_string w )
        ?? ( around_open around ( string_data one ) ) { T v → { ( _mtl_read ( slice_from_vec [u] v ) around sc mats ) } F → {} }
    }
}

// ── the scene ──

@ __gathered ( Vec f32 ) from ( Vec i32 ) named i which i wide f32 or → ( Vec f32 ) {
    : i n / ( vec_len [i32] named ) 3
    : ( Vec f32 ) out ( vec_zeroed [f32] * wide n )
    : ( Slice f32 ) to ( slice_from_vec [f32] out )
    : ( Slice f32 ) a ( slice_from_vec [f32] from )
    : ( Slice i32 ) w ( slice_from_vec [i32] named )
    : i have / ( slice_len [f32] a ) wide
    : ~ i k 0
    ~ < k n {
        : i v # i ( slice_at [i32] w + * 3 k which )
        : ~ i c 0
        ? & >= v 0 < v have {
            ~ < c wide { ( slice_put [f32] to + * wide k c ( slice_at [f32] a + * wide v c ) ) = c + c 1 }
        } { ~ < c wide { ( slice_put [f32] to + * wide k c or ) = c + c 1 } }
        = k + k 1
    }
    ^ out
}

@ __build ObjIn o inout Scene sc → v {
    : ~ ( Vec Mesh ) made ( vec_new [Mesh] )
    ~ name . o meshes { ( vec_push [Mesh] made ( mesh_new ( string_data name ) ) ) }
    ~ p . o parts {
        ? > ( vec_len [u32] . p idx ) 0 {
            : ~ b uv F
            : ~ b nrm F
            : ~ b bare F
            : ~ i k 0
            ~ < k ( vec_len [i32] . p named ) {
                ? >= # i ( vec_at [i32] . p named + k 1 ) 0 { = uv T } {}
                ? != # i ( vec_at [i32] . p named + k 2 ) -1 { = nrm T } { = bare T }
                = k + k 3
            }
            // corners that are to be flat beside others that are not get a
            // vertex of their own in each triangle
            ? & nrm bare { ( __split_flat p ) } {}
            : ~ Part q ( part_new . p material )
            = . q pos ( __gathered . o pos . p named 0 3 # f32 0.0 )
            ? uv { = . q uv ( __gathered . o uv . p named 1 2 # f32 0.0 ) } {}
            ? > ( vec_len [f32] . o col ) 0 { = . q col ( __gathered . o col . p named 0 4 # f32 1.0 ) } {}
            : ( Vec u32 ) ix ( vec_clone [u32] . p idx )
            = . q idx ix
            ? nrm {
                = . q nrm ( __gathered . o nrm . p named 2 3 # f32 0.0 )
                ( __round p q )
            } {}
            ( vec_push [Part] . ( vec_at [Mesh] made . p mesh ) parts q )
        } {}
    }
    ~ m made {
        ? > ( vec_len [Part] . m parts ) 0 {
            : i k ( scene_mesh sc ( mem_dup m ) )
            : i _n ( scene_node sc ( scene_node_new ( string_data . m name ) -1 ( mesh_at k ) ) )
        } {}
    }
    // points, or a file of nothing but vertices
    : b cloud & & == ( vec_len [ObjPart] . o parts ) 0 == ( vec_len [i32] . o points ) 0 == ( vec_len [b] . o lines ) 0
    ? | cloud > ( vec_len [i32] . o points ) 0 {
        : ~ Part q ( part_new -1 )
        ? cloud {
            = . q pos ( vec_clone [f32] . o pos )
            = . q col ( vec_clone [f32] . o col )
            ~ & > ( vec_len [f32] . q col ) 0 < * 3 ( vec_len [f32] . q col ) * 4 ( vec_len [f32] . q pos ) { ( vec_push [f32] . q col # f32 1.0 ) }
        } {
            ~ v . o points {
                ( push3 . q pos ( at3 . o pos # i v ) )
                ? > ( vec_len [f32] . o col ) 0 {
                    : ~ i c 0
                    ~ < c 4 { ( vec_push [f32] . q col ?? ( vec_get [f32] . o col + * 4 # i v c ) { T x → x F → # f32 1.0 } ) = c + c 1 }
                } {}
            }
        }
        ? > ( vec_len [f32] . q pos ) 0 {
            : i k ( scene_mesh sc ( mesh_of_part `points` q -1 ) )
            : i _n ( scene_node sc ( scene_node_new `points` -1 ( mesh_at k ) ) )
        } {}
    } {}
}

@ __split_flat ObjPart p → v {
    : i n ( vec_len [u32] . p idx )
    // (the first triangle keeps the vertex that is there)
    : ( Vec b ) taken ( vec_zeroed [b] / ( vec_len [i32] . p named ) 3 )
    : ~ i k 0
    ~ < k n {
        : i v # i ( vec_at [u32] . p idx k )
        ? == # i ( vec_at [i32] . p named + * 3 v 2 ) -1 {
            ? ( vec_at [b] taken v ) {
                : i is / ( vec_len [i32] . p named ) 3
                ( vec_push [i32] . p named ( vec_at [i32] . p named * 3 v ) )
                ( vec_push [i32] . p named ( vec_at [i32] . p named + * 3 v 1 ) )
                ( vec_push [i32] . p named # i32 -1 )
                ( vec_put [u32] . p idx k # u32 is )
            } { ( vec_put [b] taken v T ) }
        } {}
        = k + k 1
    }
}

// Normals for the vertices that name none: of its own triangle for a flat one,
// else of all triangles of its smoothing group around its place, each weighing
// as much as its angle there.
@ __round ObjPart p inout Part q → v {
    : i n ( part_vertices q )
    : ( Slice i32 ) w ( slice_from_vec [i32] . p named )
    : ~ b need F
    : ~ i k 0
    ~ < k n { ? < # i ( slice_at [i32] w + * 3 k 2 ) 0 { = need T } {} = k + k 1 }
    ? need {} { ^ }
    // the vertices that share a normal: the first of each
    : ~ ( HashMap i i ) firsts ( map_new [i i] )
    : ( Vec i ) rep ( vec_with_cap [i] n )
    = k 0
    ~ < k n {
        : i m # i ( slice_at [i32] w + * 3 k 2 )
        ? < m -1 {
            : i key | << # i ( slice_at [i32] w * 3 k ) 32 - 0 m
            ?? ( map_get [i i] firsts key \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } ) {
                T v → { ( vec_push [i] rep v ) }
                F → {
                    ( vec_push [i] rep k )
                    : ?i _s ( map_set [i i] firsts key k \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } )
                }
            }
        } { ( vec_push [i] rep ? == m -1 k -1 ) }
        = k + k 1
    }
    : ( Vec V3 ) sum ( vec_zeroed [V3] n )
    : ~ i t 0
    ~ < t ( part_triangles q ) {
        : ~ i c 0
        ~ < c 3 {
            : i va # i ( vec_at [u32] . q idx + * 3 t c )
            : i r ( vec_at [i] rep va )
            ? >= r 0 {
                : V3 a ( at3 . q pos va )
                : V3 e ( v3_sub ( at3 . q pos # i ( vec_at [u32] . q idx + * 3 t % + c 1 3 ) ) a )
                : V3 g ( v3_sub ( at3 . q pos # i ( vec_at [u32] . q idx + * 3 t % + c 2 3 ) ) a )
                : V3 x ( v3_cross e g )
                : f an ( float_atan2 ( v3_len x ) ( v3_dot e g ) )
                ( vec_put [V3] sum r ( v3_mad ( vec_at [V3] sum r ) ( v3_unit_or x ( v3_zero ) ) an ) )
            } {}
            = c + c 1
        }
        = t + t 1
    }
    = k 0
    ~ < k n {
        : i r ( vec_at [i] rep k )
        ? >= r 0 { ( put3 . q nrm k ( v3_unit ( vec_at [V3] sum r ) ) ) } {}
        = k + k 1
    }
}
