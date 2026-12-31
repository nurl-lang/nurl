// model3d/stl.nu — STL, binary and text, read and written.
//
//   ( stl_read bytes )           → ! Scene String
//   ( stl_write scene )          → ! ( Vec u ) String    binary
//   ( stl_write_text scene )     → ! ( Vec u ) String
//
// The format is a list of flat triangles. Corners at the very same place become
// one vertex, and the part has no normals: a triangle's own is what the file
// says. Colours of facets are read where they are marked (Magics, VisCAM).
// Lengths are the file's: it does not say what they are in.
//
// Many binary files begin with the word that a text begins with. A file is
// binary when its length is what its own count of triangles makes it, and a
// text when it begins with `solid` and has a `facet` or an `endsolid` in it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `textscan.nu`
$ `weld.nu`

@ __fail s why → !Scene String { ^ @ !Scene String { F ( model_error `STL` why ) } }

@ _stl_is_text ( Slice u ) b → b {
    : ~ i at 0
    ( _tx_space b at )
    ? ( _tx_is b at `solid` ) {} { ^ F }
    : i n ( slice_len [u] b )
    : ( Slice u ) front ( slice_window [u] b 0 ? < n 65536 n 65536 )
    // (no text has a zero in it)
    ? > ( slice_count_byte front 0 ) 0 { ^ F } {}
    ? | >= ( slice_find_bytes front 0 ( slice_of_str `facet` ) ) 0 >= ( slice_find_bytes front 0 ( slice_of_str `endsolid` ) ) 0 { ^ T } {}
    ^ F
}

// 0: neither.
@ _stl_triangles ( Slice u ) b → i {
    : i n ( slice_len [u] b )
    ? < n 84 { ^ -1 } {}
    ^ ( slice_u32_le b 80 )
}

@ stl_read ( Slice u ) b → !Scene String {
    : i n ( slice_len [u] b )
    : i t ( _stl_triangles b )
    ? & >= t 0 == n + 84 * 50 t { ^ ( __binary b t ) } {}
    ? ( _stl_is_text b ) { ^ ( __text b ) } {}
    // (some writers put something behind the triangles)
    ? & > t 0 >= n + 84 * 50 t { ^ ( __binary b t ) } {}
    ? >= t 0 { ^ ( __fail `it is shorter than its count of triangles says` ) } {}
    ^ ( __fail `neither a text that begins with 'solid' nor long enough for a binary file` )
}

@ __one_part Part p String name → !Scene String {
    : ~ Scene sc ( scene_new ( string_data name ) )
    ( __add_part sc p name )
    ^ @ !Scene String { T sc }
}

@ __add_part inout Scene sc Part p String name → v {
    // bounded: the triangles once more
    : i m ( scene_mesh sc ( mesh_of_part ( string_data name ) ( mem_dup p ) -1 ) )
    : i _n ( scene_node sc ( scene_node_new ( string_data name ) -1 ( mesh_at m ) ) )
}

// 0: none, 1: Magics (a mark in the header), 2: VisCAM (a bit in each facet that
// has a colour). Of a file whose first facet has none, __facets tells whether
// another has.
@ __colours ( Slice u ) b i t → i {
    : ( Slice u ) head ( slice_window [u] b 0 80 )
    ? >= ( slice_find_bytes head 0 ( slice_of_str `COLOR=` ) ) 0 { ^ 1 } {}
    ^ ? & > t 0 >= ( slice_u16_le b 132 ) 32768 2 0
}

@ __five i v i at → f32 { ^ # f32 ( srgb_to_linear / # f & >> v at 31 31.0 ) }

@ __binary ( Slice u ) b i t → !Scene String {
    : ~ i how ( __colours b t )
    : ~ Weld w ( _weld_new * 3 t > how 0 )
    // bounded: t is what the file's length allows, 50 bytes each
    : ( Vec u32 ) idx ( vec_zeroed [u32] * 3 t )
    : ~ i marks 0
    ? ! ( __facets b t how w ( slice_from_vec [u32] idx ) marks ) { ^ ( __fail `a corner is not a finite number` ) } {}
    ? & == how 0 >= marks 32768 {
        = how 2
        = w ( _weld_new * 3 t T )
        : b _f ( __facets b t how w ( slice_from_vec [u32] idx ) marks )
    } {}
    : ~ Part p ( part_new -1 )
    ? > how 0 {
        : i at ( slice_find_bytes ( slice_window [u] b 0 80 ) 0 ( slice_of_str `COLOR=` ) )
        ~ m . w mark {
            : i c # i m
            ? & == how 1 >= c 32768 {
                // the colour of the whole
                : ~ i k 0
                ~ < k 3 { ( vec_push [f32] . p col # f32 ( srgb_to_linear / # f ( slice_byte b + + at 6 k ) 255.0 ) ) = k + k 1 }
            } ? & == how 2 < c 32768 {
                // white: as if it had none
                ( vec_push [f32] . p col # f32 1.0 ) ( vec_push [f32] . p col # f32 1.0 ) ( vec_push [f32] . p col # f32 1.0 )
            } {
                : i r ? == how 1 0 10
                ( vec_push [f32] . p col ( __five c r ) ) ( vec_push [f32] . p col ( __five c 5 ) ) ( vec_push [f32] . p col ( __five c - 10 r ) )
            }
            ( vec_push [f32] . p col # f32 1.0 )
        }
    } {}
    = . p pos . w pos
    = . p idx idx
    // the header is a text, or nothing that can be shown
    : ~ String name ( string_new )
    : ~ i k 0
    ~ < k 80 {
        : i c ( slice_byte b k )
        ? | < c 32 > c 126 { break } {}
        ( string_push_char name c )
        = k + k 1
    }
    ^ ( __one_part p ( string_trim name ) )
}

// `marks`: the bits that any facet's last two bytes have.
simd @ __facets ( Slice u ) b i t i how inout Weld w ( Slice u32 ) idx inout i marks → b {
    : ~ i k 0
    ~ < k t {
        : ( Slice u ) f0 ( slice_window [u] b + 84 * 50 k 50 )
        : i said ( slice_u16_le f0 48 )
        = marks | marks said
        : i mark ? | == how 0 & == how 2 < said 32768 0 said
        : ( Slice u32 ) to ( slice_window [u32] idx * 3 k 3 )
        : ~ i c 0
        ~ < c 3 {
            : i x ( slice_u32_le f0 + 12 * 12 c )
            : i y ( slice_u32_le f0 + 16 * 12 c )
            : i z ( slice_u32_le f0 + 20 * 12 c )
            : i e 0x7F800000
            ? | | == & x e e == & y e e == & z e e { ^ F } {}
            ( slice_put [u32] to c # u32 ( _weld_at w x y z mark ) )
            = c + c 1
        }
        = k + k 1
    }
    ^ T
}

@ __text ( Slice u ) b → !Scene String {
    : TxTens t ( _tx_tens )
    : i n ( slice_len [u] b )
    : ~ Scene sc ( scene_new `` )
    : ~ String name ( string_new )
    // (a corner takes 14 bytes and more)
    : ~ Weld w ( _weld_new 0 F )
    : ~ ( Vec u32 ) idx ( vec_new [u32] )
    : ~ i corners 0
    : ~ i first 0
    : ~ i last 0
    : ~ i at 0
    ~ < at n {
        ( _tx_blank b at )
        : i c | ( slice_byte b at ) 32
        ? & == c 118 == | ( slice_byte b + at 1 ) 32 101 {
            // vertex
            = at + at 6
            : f x ( _tx_num b t at )
            : f y ( _tx_num b t at )
            : f z ( _tx_num b t at )
            : f32 sx # f32 x
            : f32 sy # f32 y
            : f32 sz # f32 z
            ? == 0.0 + + * 0.0 # f sx * 0.0 # f sy * 0.0 # f sz {} {
                : ~ String why ( string_from `line ` )
                ( string_push_int why + 1 ( slice_count_byte ( slice_window [u] b 0 ? > at n n at ) 10 ) )
                ( string_push_str why `: a vertex is three finite numbers` )
                ^ ( __fail ( string_data why ) )
            }
            ( _weld_room w )
            : i v ( _weld_at w ( f32_to_bits sx ) ( f32_to_bits sy ) ( f32_to_bits sz ) 0 )
            ? == corners 0 { = first v } {}
            ? >= corners 2 { ( vec_push [u32] idx # u32 first ) ( vec_push [u32] idx # u32 last ) ( vec_push [u32] idx # u32 v ) } {}
            = last v
            = corners + corners 1
        } ? & == c 111 ( _tx_is b at `outer` ) { = corners 0 } ? & == c 101 ( _tx_is b at `endsolid` ) {
            ( __solid sc w idx name )
            = w ( _weld_new 0 F )
            = idx ( vec_new [u32] )
        } ? & == c 102 ( _tx_is b at `facet` ) { = corners 0 } ? & == c 115 ( _tx_is b at `solid` ) {
            = at + at 5
            // bounded: one line of the file
            = name ( _tx_string ( _tx_rest b at ) )
            continue
        } {}
        = at ( _tx_next_line b at )
    }
    // (a file that is cut off ends without `endsolid`)
    ( __solid sc w idx name )
    ^ @ !Scene String { T sc }
}

@ __solid inout Scene sc Weld w ( Vec u32 ) idx String name → v {
    ? == 0 ( vec_len [u32] idx ) { ^ } {}
    : ~ Part p ( part_new -1 )
    // bounded: the triangles once more
    = . p pos ( vec_clone [f32] . w pos )
    // bounded: the triangles once more
    = . p idx ( vec_clone [u32] idx )
    ( __add_part sc p name )
}

// ── writing ──

@ __normal Part p i t → V3 {
    : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 t ) )
    : V3 b2 ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 1 ) )
    : V3 c ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 t 2 ) )
    ^ ( v3_unit_or ( v3_cross ( v3_sub b2 a ) ( v3_sub c a ) ) ( v3_zero ) )
}

@ stl_write Scene sc → !( Vec u ) String {
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ @ !( Vec u ) String { F ( model_error `STL` ( string_data wrong ) ) } } {}
    ? ( _is_wild sc ) { ^ @ !( Vec u ) String { F ( model_error `STL` `a vertex that is not finite` ) } } {}
    : Pose pose ( pose_at sc -1 0.0 )
    : ( Vec FlatPart ) all ( _flat_parts sc pose )
    : ~ i t 0
    ~ f all { = t + t ( part_triangles ( vec_at [Part] . ( vec_at [Mesh] . sc meshes . f mesh ) parts . f part ) ) }
    ? > t 4294967295 { ^ @ !( Vec u ) String { F ( model_error `STL` `more triangles than the format counts` ) } } {}
    // bounded: what is written
    : ( Vec u ) out ( vec_zeroed [u] + 84 * 50 t )
    : ( Slice u ) o ( slice_from_vec [u] out )
    : i _c ( slice_copy [u] ( slice_window [u] o 0 80 ) ( slice_of_str `binary STL, NURL model3d` ) )
    ( slice_put_u32_le o 80 t )
    : ~ i at 84
    ~ f all {
        : Part p ( _flat_part sc pose f )
        : ( Slice f32 ) pos ( slice_from_vec [f32] . p pos )
        : ( Slice u32 ) ix ( slice_from_vec [u32] . p idx )
        : ~ i k 0
        ~ < k ( part_triangles p ) {
            : ( Slice u ) w ( slice_window [u] o at 50 )
            : V3 n ( __normal p k )
            ( slice_put_u32_le w 0 ( f32_to_bits # f32 . n x ) )
            ( slice_put_u32_le w 4 ( f32_to_bits # f32 . n y ) )
            ( slice_put_u32_le w 8 ( f32_to_bits # f32 . n z ) )
            : ~ i c 0
            ~ < c 3 {
                : i v * 3 # i ( slice_at [u32] ix + * 3 k c )
                ( slice_put_u32_le w + 12 * 12 c ( f32_to_bits ( slice_at [f32] pos v ) ) )
                ( slice_put_u32_le w + 16 * 12 c ( f32_to_bits ( slice_at [f32] pos + v 1 ) ) )
                ( slice_put_u32_le w + 20 * 12 c ( f32_to_bits ( slice_at [f32] pos + v 2 ) ) )
                = c + c 1
            }
            = at + at 50
            = k + k 1
        }
    }
    ^ @ !( Vec u ) String { T out }
}

@ __v3_text String o f32 x f32 y f32 z TxTens t → v {
    ( string_push_char o 32 ) ( _tx_push_f32 o x t ) ( string_push_char o 32 ) ( _tx_push_f32 o y t ) ( string_push_char o 32 ) ( _tx_push_f32 o z t )
    ( string_push_char o 10 )
}

@ stl_write_text Scene sc → !( Vec u ) String {
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ @ !( Vec u ) String { F ( model_error `STL` ( string_data wrong ) ) } } {}
    ? ( _is_wild sc ) { ^ @ !( Vec u ) String { F ( model_error `STL` `a vertex that is not finite` ) } } {}
    : Pose pose ( pose_at sc -1 0.0 )
    : TxTens t ( _tx_tens )
    : ~ String o ( string_new )
    : ( Vec FlatPart ) all ( _flat_parts sc pose )
    ~ f all {
        : Part p ( _flat_part sc pose f )
        ( string_push_str o `solid ` ) ( string_append o ( _flat_name sc f ) ) ( string_push_char o 10 )
        : ~ i k 0
        ~ < k ( part_triangles p ) {
            : V3 n ( __normal p k )
            ( string_push_str o `facet normal` ) ( __v3_text o # f32 . n x # f32 . n y # f32 . n z t )
            ( string_push_str o `outer loop\n` )
            : ~ i c 0
            ~ < c 3 {
                : i v * 3 # i ( vec_at [u32] . p idx + * 3 k c )
                ( string_push_str o `vertex` )
                ( __v3_text o ( vec_at [f32] . p pos v ) ( vec_at [f32] . p pos + v 1 ) ( vec_at [f32] . p pos + v 2 ) t )
                = c + c 1
            }
            ( string_push_str o `endloop\nendfacet\n` )
            = k + k 1
        }
        ( string_push_str o `endsolid ` ) ( string_append o ( _flat_name sc f ) ) ( string_push_char o 10 )
    }
    // bounded: what is written
    ^ @ !( Vec u ) String { T ( slice_to_vec [u] ( string_bytes o ) ) }
}
