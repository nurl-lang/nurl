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
// Points are parts of their own, of the object and the material they are in.
// Lines, curves and surfaces are passed over. Lengths are the file's: it does
// not say what they are in.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `budget.nu`
$ `files.nu`
$ `flat.nu`
$ `textscan.nu`
$ `mtl.nu`

// Vertices of a part as they are named: place, coordinate and normal, each a
// number from 0 on. No coordinate: -1. No normal: -1, or -2 - s where
// smoothing group s makes it. Of `points` there are no triangles.
: ObjPart { i mesh i material b points ( Vec i32 ) named ( Vec u32 ) idx }

// The corners of a face ahead of the places they name: `at` in `idx` of part
// `part` its triangles are to be.
: ObjLate { i part i at ( Vec i ) corners }

// Is what was read from `from` up to `at` a 0 that is written there, and not the
// want of a number?
@ __is_zero ( Slice u ) b i from i at → b {
    : i next ( slice_byte b at )
    ^ & > at from & ( _tx_digit ( slice_byte b - at 1 ) ) | <= next 32 == next 47
}

// The number that `by`, less than 0, counts back to from `n`; -2 where there is none.
@ __back i n i by → i { ^ ? < + n by 0 -2 + n by }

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
    ( Vec ObjLate ) late
    ( Vec b ) lines  // one, where there are any
}

// Where the text begins: past the mark that says it is UTF-8.
@ __begins ( Slice u ) b → i { ^ ? & & == ( slice_byte b 0 ) 239 == ( slice_byte b 1 ) 187 == ( slice_byte b 2 ) 191 3 0 }

// How many lines begin with `v`, `vt` and `vn`.
: ObjCounts { i v i vt i vn }

@ __count ( Slice u ) b → ObjCounts {
    : ~ ObjCounts c @ ObjCounts { 0 0 0 }
    : i n ( slice_len [u] b )
    : ~ i at ( __begins b )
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

// The vertex of part `part` that is named so, made where there is none yet. (A
// file may name one place in any number of ways: after 64 of them it is not
// looked for any more, and the corner gets a vertex of its own.)
inline @ __vertex ( Vec i32 ) head ( Vec ObjSeen ) seen ( Vec i32 ) named i part i v i t i n → i {
    ~ <= ( vec_len [i32] head ) v { ( vec_push [i32] head # i32 -1 ) }
    : i first # i ( vec_at [i32] head v )
    : ~ i at first
    : ~ i looks 64
    ~ >= at 0 {
        : ObjSeen s ( vec_at [ObjSeen] seen at )
        ? & & == # i . s uv t == # i . s nrm n == # i . s part part { ^ # i . s is } {}
        = looks - looks 1
        = at ? > looks 0 # i . s next -1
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
    : ObjIn o @ ObjIn { ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_new [i32] ) ( vec_new [ObjSeen] ) ( vec_new [ObjPart] ) ( vec_new [String] ) ( vec_new [ObjLate] ) ( vec_new [b] ) }
    : ~ Scene sc ( scene_new `` )
    : String why ( __lines bytes around o sc )
    ? > ( string_len why ) 0 { ^ @ !Scene String { F why } } {}
    ( __build o sc )
    ^ @ !Scene String { T sc }
}

@ __too_much → String { ^ ( model_error `OBJ` `its names are used so often that they unfold to far more than the file holds` ) }

// A mesh's name in the file: object and group.
@ __key String object String group → String {
    // bounded: one at a time; `__part_for` asks for those that are kept
    : ~ String k ( string_clone object )
    ( string_push_char k 10 ) ( string_append k group )
    ^ k
}

// Where faces and points go: the object and group, the mesh of them (-1: to be
// asked for), the material; and what names may still take.
: ObjPlace { String object String group i mesh i material Budget ask }

// The part of the object and material at hand, for faces or for points.
@ __part_for ObjIn o inout ObjPlace at ( Dict i ) meshes inout ( HashMap i i ) parts b points → i {
    ? < . at mesh 0 {
        : String key ( __key . at object . at group )
        ?? ( dict_get [i] meshes ( string_data key ) ) { T v → { = . at mesh v } F → {} }
        ? < . at mesh 0 {
            // (a line of three letters can name a group under an object of a long name)
            ? ( budget_take . at ask * 3 + ( _tx_name_room ( string_len . at object ) ) ( _tx_name_room ( string_len . at group ) ) ) {} { ^ -1 }
            = . at mesh ( vec_len [String] . o meshes )
            // bounded: asked for just now, with its key
            ( vec_push [String] . o meshes ( string_clone ? > ( string_len . at group ) 0 . at group . at object ) )
            : b _s ( dict_set [i] meshes ( string_data key ) . at mesh )
        } {}
    } {}
    : i key + + << . at mesh 32 << + . at material 1 1 ? points 1 0
    ?? ( map_get [i i] parts key \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } ) { T v → { ^ v } F → {} }
    : i k ( vec_len [ObjPart] . o parts )
    ( vec_push [ObjPart] . o parts @ ObjPart { . at mesh . at material points ( vec_new [i32] ) ( vec_new [u32] ) } )
    : ?i _s ( map_set [i i] parts key k \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } )
    ^ k
}

@ __lines ( Slice u ) b Around around ObjIn o inout Scene sc → String {
    : TxTens ten ( _tx_tens )
    : i n ( slice_len [u] b )
    : ~ ObjCounts all @ ObjCounts { -1 0 0 }  // counted when a face is ahead of its vertices
    : ~ ( Dict i ) mats ( dict_new [i] )
    : ~ Pics pics ( _pics_new )
    : ~ ( Dict i ) meshes ( dict_new [i] )
    : ~ ( HashMap i i ) parts ( map_new [i i] )
    : ~ ObjPlace here @ ObjPlace { ( string_new ) ( string_new ) -1 -1 ( budget_new n ) }
    // the parts of there for faces and for points, -1: to be asked for
    : ~ i part -1
    : ~ i dots -1
    : ~ i smooth 0
    : ~ ( Vec i ) corners ( vec_new [i] )
    : ~ ( Vec i ) cut ( vec_new [i] )
    : ~ i at ( __begins b )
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
            ? < part 0 { = part ( __part_for o here meshes parts F ) ? < part 0 { ^ ( __too_much ) } {} } {}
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
                    ? ( __is_zero b from at ) { ^ ( __at_line b from `a face names vertex 0, and they are counted from 1` ) } {}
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
                : i v ? < v0 0 + / ( vec_len [f32] . o pos ) 3 v0 - v0 1
                // (-1 is a corner without one: nothing counts back to it)
                : i t ? < t0 0 ( __back / ( vec_len [f32] . o uv ) 2 t0 ) - t0 1
                : i m ? == n0 0 none ? < n0 0 + / ( vec_len [f32] . o nrm ) 3 n0 - n0 1
                ? | | | < v 0 >= v nv | < t -1 >= t nt | & < m 0 != n0 0 >= m nn {
                    // (or is not there yet)
                    ? < . all v 0 {
                        = all ( __count b )
                        = nv . all v = nt . all vt = nn . all vn
                    } {}
                    ? | | | < v 0 >= v nv | < t -1 >= t nt | & < m 0 != n0 0 >= m nn { ^ ( __at_line b from `a face names a vertex that is not there` ) } {}
                } {}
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
                : ~ b ahead F
                ? >= . all v 0 { ~ k corners { ? >= * 3 # i ( vec_at [i32] . p named * 3 k ) ( vec_len [f32] . o pos ) { = ahead T } {} } } {}
                ? ahead {
                    // bounded: a face's corners, as many as its line has
                    ( vec_push [ObjLate] . o late @ ObjLate { part ( vec_len [u32] . p idx ) ( vec_clone [i] corners ) } )
                    : i _r ( vec_len [i] corners )
                    : ~ i k 0
                    ~ < k * 3 - _r 2 { ( vec_push [u32] . p idx # u32 a ) = k + k 1 }
                } { ( __cut . o pos . p named corners cut . p idx ) }
            } {}
        } ? & == c 117 ( _tx_is b at `usemtl` ) {
            = at + at 6
            // bounded: one line of the file
            : String name ( _tx_string ( _tx_rest b at ) )
            : i known ?? ( dict_get [i] mats ( string_data name ) ) { T v → v F → -1 }
            = . here material ? < known -1 - -2 known known
            ? & == known -1 > ( string_len name ) 0 {
                // one that no library has said anything of yet
                = . here material ( scene_material sc ( material_new ( string_data name ) ( v3_all 0.8 ) 0.0 0.5 ) )
                : b _s ( dict_set [i] mats ( string_data name ) - -2 . here material )
            } {}
            = part -1
            = dots -1
            continue
        } ? & == c 109 ( _tx_is b at `mtllib` ) {
            = at + at 6
            : ( Slice u ) names ( _tx_rest b at )
            ( __libraries names around sc pics mats )
            continue
        } ? & | == c 111 == c 103 <= d 32 {
            = at + at 1
            // bounded: one line of the file
            : String name ( _tx_name ( _tx_rest b at ) )
            ? == c 111 { = . here object name = . here group ( string_new ) } { = . here group name }
            = . here mesh -1
            = part -1
            = dots -1
            continue
        } ? & == c 115 | == d 32 == d 9 {
            = at + at 2
            // (`off` is no number: 0)
            = smooth ( _tx_int b at )
            ? | < smooth 0 > smooth 1073741824 { = smooth 1073741824 } {}
        } ? & == c 112 | == d 32 == d 9 {
            = at + at 2
            ? < dots 0 { = dots ( __part_for o here meshes parts T ) ? < dots 0 { ^ ( __too_much ) } {} } {}
            : ObjPart p ( vec_at [ObjPart] . o parts dots )
            ~ T {
                : i from at
                : i v0 ( _tx_int b at )
                ? == v0 0 {
                    ? ( __is_zero b from at ) { ^ ( __at_line b from `a point names vertex 0, and they are counted from 1` ) } {}
                    break
                } {}
                : i have / ( vec_len [f32] . o pos ) 3
                ? & > v0 have < . all v 0 { = all ( __count b ) } {}
                : i v ? < v0 0 + have v0 - v0 1
                ? | < v 0 >= v ? >= . all v 0 . all v have { ^ ( __at_line b at `a point names a vertex that is not there` ) } {}
                ( vec_push [i32] . p named # i32 v ) ( vec_push [i32] . p named # i32 -1 ) ( vec_push [i32] . p named # i32 -1 )
            }
        } ? & == c 108 | == d 32 == d 9 { ? == 0 ( vec_len [b] . o lines ) { ( vec_push [b] . o lines T ) } {} } {}
        = at ( _tx_next_line b at )
    }
    // faces whose places have come after them
    : ( Vec u32 ) made ( vec_new [u32] )
    ~ q . o late {
        : ObjPart p ( vec_at [ObjPart] . o parts . q part )
        ( vec_clear [u32] made )
        ( __cut . o pos . p named . q corners cut made )
        : ~ i k 0
        ~ < k ( vec_len [u32] made ) { ( vec_put [u32] . p idx + . q at k ( vec_at [u32] made k ) ) = k + k 1 }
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

// The corners of a face as triangles, two fewer than it has corners.
@ __cut ( Vec f32 ) pos ( Vec i32 ) named ( Vec i ) corners ( Vec i ) cut ( Vec u32 ) idx → v {
    : i n ( vec_len [i] corners )
    ? == n 4 {
        : V3 a ( __place pos # i ( vec_at [i32] named * 3 ( vec_at [i] corners 0 ) ) )
        : V3 b2 ( __place pos # i ( vec_at [i32] named * 3 ( vec_at [i] corners 1 ) ) )
        : V3 c ( __place pos # i ( vec_at [i32] named * 3 ( vec_at [i] corners 2 ) ) )
        : V3 d ( __place pos # i ( vec_at [i32] named * 3 ( vec_at [i] corners 3 ) ) )
        // cut from the first corner, unless one of the other two turns inwards
        : V3 l ( v3_cross ( v3_sub b2 a ) ( v3_sub c a ) )
        : V3 r ( v3_cross ( v3_sub c a ) ( v3_sub d a ) )
        : i k ? < ( v3_dot l r ) 0.0 1 0
        : ~ i q 0
        ~ < q 2 {
            ( vec_push [u32] idx # u32 ( vec_at [i] corners k ) )
            ( vec_push [u32] idx # u32 ( vec_at [i] corners + + k q 1 ) )
            ( vec_push [u32] idx # u32 ( vec_at [i] corners & + + k q 2 3 ) )
            = q + q 1
        }
        ^
    } {}
    // bounded: a face's corners, as many as its line has
    : ( Vec V3 ) line ( vec_with_cap [V3] n )
    ~ k corners { ( vec_push [V3] line ( __place pos # i ( vec_at [i32] named * 3 k ) ) ) }
    ( vec_clear [i] cut )
    ( _polygon_cut line cut )
    ~ k cut { ( vec_push [u32] idx # u32 ( vec_at [i] corners k ) ) }
}

// The library `name`, once however often it is asked for; F where there is none.
@ __library s name Around around inout Scene sc inout Pics pics inout ( Dict i ) mats → b {
    : ~ String key ( string_from `lib ` )
    ( string_push_str key name )
    ? | ( dict_has [i] . pics known ( string_data key ) ) ( dict_has [i] . pics known `no more libraries` ) { ^ T } {}
    ?? ( around_open around name ) {
        T v → {
            : b _n ( _pics_first pics ( string_data key ) )
            // (the same under another name: its reading counts, for there is no
            // end to names)
            : ( Slice u ) b ( slice_from_vec [u] v )
            : ~ String same ( string_from `=lib ` )
            ( string_push_int same ( slice_len [u] b ) ) ( string_push_char same 32 ) ( string_push_int same ( hash_untrusted_bytes b ) )
            ? ( _pics_first pics ( string_data same ) ) { ( _mtl_read b around sc pics mats ) } { ? ( _pics_take pics ( slice_len [u] b ) ) {} { : b _t ( _pics_first pics `no more libraries` ) } }
            ^ T
        }
        F → { ^ F }
    }
}

// Libraries of materials: one name, which may have blanks in it, or several.
@ __libraries ( Slice u ) names Around around inout Scene sc inout Pics pics inout ( Dict i ) mats → v {
    // bounded: one line of the file
    : String whole ( _tx_string names )
    ? ( __library ( string_data whole ) around sc pics mats ) { ^ } {}
    : ~ i at 0
    ~ < at ( slice_len [u] names ) {
        : ( Slice u ) w ( _tx_word names at )
        ? == ( slice_len [u] w ) 0 { break } {}
        // bounded: one word of it
        : String one ( _tx_string w )
        : b _l ( __library ( string_data one ) around sc pics mats )
    }
}

// ── the scene ──

@ __gathered ( Vec f32 ) from ( Vec i32 ) named i which i wide f32 or → ( Vec f32 ) {
    : i n / ( vec_len [i32] named ) 3
    // bounded: as many as the file's corners name, each with bytes of its own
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
    : ( Vec b ) shaded ( vec_new [b] )
    // the smoothing groups there are: `only` is one of them, `several` says that
    // there are more; 0, where no normal is to be made
    : ~ i only 0
    : ~ b several F
    ~ p . o parts {
        : ~ b nrm F
        : ~ b bare F
        : ( Slice i32 ) w ( slice_from_vec [i32] . p named )
        : ~ i k 2
        ~ < k ( slice_len [i32] w ) {
            : i m # i ( slice_at [i32] w k )
            ? >= m 0 { = nrm T } ? == m -1 { = bare T } {
                = nrm T
                ? == only 0 { = only m } { ? != only m { = several T } {} }
            }
            = k + k 3
        }
        // corners that are to be flat beside others that are not get a vertex of
        // their own in each triangle
        ? & nrm bare { ( __split_flat p ) ? == only 0 { = only -1 } {} } {}
        ( vec_push [b] shaded nrm )
    }
    : ObjRound round ( __round o shaded only several )
    : ~ i j 0
    ~ p . o parts {
        ? | . p points > ( vec_len [u32] . p idx ) 0 {
            : ~ b uv F
            : ~ i k 1
            ~ < k ( vec_len [i32] . p named ) { ? >= # i ( vec_at [i32] . p named k ) 0 { = uv T } {} = k + k 3 }
            : ~ Part q ( part_new . p material )
            = . q pos ( __gathered . o pos . p named 0 3 # f32 0.0 )
            ? uv { = . q uv ( __gathered . o uv . p named 1 2 # f32 0.0 ) } {}
            ? > ( vec_len [f32] . o col ) 0 { = . q col ( __gathered . o col . p named 0 4 # f32 1.0 ) } {}
            // bounded: the triangles once more
            : ( Vec u32 ) ix ( vec_clone [u32] . p idx )
            = . q idx ix
            ? ( vec_at [b] shaded j ) {
                = . q nrm ( __gathered . o nrm . p named 2 3 # f32 0.0 )
                ( __shade round j . q nrm )
            } {}
            ? > ( vec_len [f32] . q pos ) 0 { ( vec_push [Part] . ( vec_at [Mesh] made . p mesh ) parts q ) } {}
        } {}
        = j + j 1
    }
    ~ m made {
        : i n ( vec_len [Part] . m parts )
        ? > n 0 {
            // bounded: the meshes once more, for as long as this takes
            : i k ( scene_mesh sc ( mem_dup m ) )
            : i _n ( scene_node sc ( scene_node_new ( string_data . m name ) -1 ( mesh_at k ) ) )
        } {}
    }
    // a file of nothing but vertices is a cloud of them
    ? & & == ( vec_len [ObjPart] . o parts ) 0 == ( vec_len [b] . o lines ) 0 > ( vec_len [f32] . o pos ) 0 {
        : ~ Part q ( part_new -1 )
        // bounded: the vertices once more
        = . q pos ( vec_clone [f32] . o pos )
        // bounded: the vertices once more
        = . q col ( vec_clone [f32] . o col )
        ~ & > ( vec_len [f32] . q col ) 0 < * 3 ( vec_len [f32] . q col ) * 4 ( vec_len [f32] . q pos ) { ( vec_push [f32] . q col # f32 1.0 ) }
        : i k ( scene_mesh sc ( mesh_of_part `points` q -1 ) )
        : i _n ( scene_node sc ( scene_node_new `points` -1 ( mesh_at k ) ) )
    } {}
}

@ __split_flat ObjPart p → v {
    : i n ( vec_len [u32] . p idx )
    // (the first triangle keeps the vertex that is there)
    // bounded: as many as the part has vertices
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
// else of all triangles of its smoothing group around its place, whatever part
// they are in, each weighing as much as its angle there. `rep` has, for the
// vertices of all shaded parts one after another (part j's from `from` j on),
// which of the sums is theirs, -1 for one that has its normal.
: ObjRound { ( Vec i ) from ( Vec i32 ) rep ( Vec V3 ) sum }

@ __round ObjIn o ( Vec b ) shaded i only b several → ObjRound {
    : ~ ObjRound r @ ObjRound { ( vec_new [i] ) ( vec_new [i32] ) ( vec_new [V3] ) }
    ? == only 0 { ^ r } {}
    // the sum of each place, + 1, or, of several groups, of a place and a group
    // bounded: as many as the file has vertices
    : ( Vec i32 ) by_place ( vec_zeroed [i32] ? several 0 / ( vec_len [f32] . o pos ) 3 )
    : ~ ( HashMap i i ) by_both ( map_new [i i] )
    : ~ i sums 0
    : ~ i j 0
    ~ p . o parts {
        ( vec_push [i] . r from ( vec_len [i32] . r rep ) )
        ? ( vec_at [b] shaded j ) {
            : ( Slice i32 ) w ( slice_from_vec [i32] . p named )
            : i n / ( slice_len [i32] w ) 3
            : ~ i k 0
            ~ < k n {
                : i m # i ( slice_at [i32] w + * 3 k 2 )
                : ~ i s0 -1
                ? < m -1 {
                    : i place # i ( slice_at [i32] w * 3 k )
                    ? several {
                        : i key | << place 32 - 0 m
                        ?? ( map_get [i i] by_both key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) {
                            T v → { = s0 v }
                            F → {
                                = s0 sums
                                = sums + sums 1
                                : ?i _s ( map_set [i i] by_both key s0 \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
                            }
                        }
                    } {
                        = s0 - # i ( vec_at [i32] by_place place ) 1
                        ? < s0 0 { = s0 sums = sums + sums 1 ( vec_put [i32] by_place place # i32 + s0 1 ) } {}
                    }
                } { ? == m -1 { = s0 sums = sums + sums 1 } {} }
                ( vec_push [i32] . r rep # i32 s0 )
                = k + k 1
            }
        } {}
        = j + j 1
    }
    ? == sums 0 { ^ r } {}
    // bounded: as many as places and groups that the file's corners name
    : ( Vec V3 ) sum ( vec_zeroed [V3] sums )
    = j 0
    ~ p . o parts {
        ? ( vec_at [b] shaded j ) {
            : i from ( vec_at [i] . r from j )
            : ( Slice u32 ) ix ( slice_from_vec [u32] . p idx )
            : ~ i t 0
            ~ < t / ( slice_len [u32] ix ) 3 {
                : i a # i ( slice_at [u32] ix * 3 t )
                : i b2 # i ( slice_at [u32] ix + * 3 t 1 )
                : i c # i ( slice_at [u32] ix + * 3 t 2 )
                : i ra # i ( vec_at [i32] . r rep + from a )
                : i rb # i ( vec_at [i32] . r rep + from b2 )
                : i rc # i ( vec_at [i32] . r rep + from c )
                ? | | >= ra 0 >= rb 0 >= rc 0 {
                    : V3 pa ( __place . o pos # i ( vec_at [i32] . p named * 3 a ) )
                    : V3 pb ( __place . o pos # i ( vec_at [i32] . p named * 3 b2 ) )
                    : V3 pc ( __place . o pos # i ( vec_at [i32] . p named * 3 c ) )
                    ( __add_corner sum ra pa pb pc )
                    ( __add_corner sum rb pb pc pa )
                    ( __add_corner sum rc pc pa pb )
                } {}
                = t + t 1
            }
        } {}
        = j + j 1
    }
    = . r sum sum
    ^ r
}

@ __add_corner ( Vec V3 ) sum i r V3 a V3 b2 V3 c → v {
    ? < r 0 { ^ } {}
    : V3 e ( v3_sub b2 a )
    : V3 g ( v3_sub c a )
    : V3 x ( v3_cross e g )
    : f an ( float_atan2 ( v3_len x ) ( v3_dot e g ) )
    ( vec_put [V3] sum r ( v3_mad ( vec_at [V3] sum r ) ( v3_unit_or x ( v3_zero ) ) an ) )
}

// The normals of part j that are made.
@ __shade ObjRound r i j ( Vec f32 ) nrm → v {
    ? == ( vec_len [V3] . r sum ) 0 { ^ } {}
    : i from ( vec_at [i] . r from j )
    : ~ i k 0
    ~ < k / ( vec_len [f32] nrm ) 3 {
        : i s0 # i ( vec_at [i32] . r rep + from k )
        ? >= s0 0 { ( put3 nrm k ( v3_unit ( vec_at [V3] . r sum s0 ) ) ) } {}
        = k + k 1
    }
}
