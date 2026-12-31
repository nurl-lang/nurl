// model3d/mtl.nu — the materials of an OBJ, with the physically based keys that
// most writers add (Pr Pm Pc Pcr Ps aniso, map_Pr map_Pm norm, Ke).
//
// An old material has a shininess where a new one has a roughness: the one is
// made of the other, r = √(2 / (Ns + 2)).
//
// `mats` has the scene's number of each material by its name, and -2 less that
// number for one that was asked for before a library said what it is. `pics` are
// the pictures of the whole file, whatever library names them.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/dict.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `pics.nu`
$ `textscan.nu`

// The textures of the material being read, until it is whole.
: MtlMaps { TexRef color TexRef rough TexRef metal TexRef normal TexRef emit TexRef alpha b height b is_new f ns b has_pr b has_pm b has_ke }

@ __no_maps → MtlMaps { ^ @ MtlMaps { ( tex_none ) ( tex_none ) ( tex_none ) ( tex_none ) ( tex_none ) ( tex_none ) F F -1.0 F F F } }

@ __mtl_v3 ( Slice u ) b TxTens t inout i at V3 or → V3 {
    : f x ( _tx_num b t at )
    ? == x x {} { ^ or }
    : f y ( _tx_num b t at )
    : f z ( _tx_num b t at )
    ^ ? & == y y == z z @ V3 { x y z } @ V3 { x x x }
}

@ __mtl_f ( Slice u ) b TxTens t inout i at f or → f {
    : f x ( _tx_num b t at )
    ^ ? == 0.0 * 0.0 x x or
}

@ _mtl_read ( Slice u ) b Around around inout Scene sc inout Pics pics inout ( Dict i ) mats → v {
    : TxTens t ( _tx_tens )
    : i n ( slice_len [u] b )
    : ~ Material m ( material_new `` ( v3_all 0.8 ) 0.0 0.5 )
    : ~ MtlMaps maps ( __no_maps )
    : ~ i at 0
    ~ < at n {
        : ( Slice u ) w ( _tx_word b at )
        // bounded: one word of the file at a time
        : String key ( string_to_lower ( _tx_string w ) )
        : s k ( string_data key )
        ? != 0 ( nurl_str_eq k `newmtl` ) {
            ( __finish sc pics m maps mats )
            // bounded: one line of the file at a time
            : String name ( _tx_string ( _tx_rest b at ) )
            = m ( material_new ( string_data name ) ( v3_all 0.8 ) 0.0 0.5 )
            = maps ( __no_maps )
            = . maps is_new T
            continue
        } {}
        ? | != 0 ( nurl_str_starts k `map_` ) | | != 0 ( nurl_str_eq k `bump` ) != 0 ( nurl_str_eq k `norm` ) != 0 ( nurl_str_eq k `refl` ) {
            ( __map k b t at around sc pics m maps )
            continue
        } {}
        ? != 0 ( nurl_str_eq k `kd` ) { = . m base ( __mtl_v3 b t at . m base ) } {}
        ? != 0 ( nurl_str_eq k `ke` ) { = . m emit ( __mtl_v3 b t at . m emit ) = . maps has_ke T } {}
        ? != 0 ( nurl_str_eq k `ks` ) {
            : V3 c ( __mtl_v3 b t at ( v3_all 0.5 ) )
            : f most ( f_max . c x ( f_max . c y . c z ) )
            = . m spec ( f_clamp * 2.0 most 0.0 1.0 )
            ? > most 0.0 { = . m spec_tint ( v3_scale c / 1.0 most ) } {}
        } {}
        ? != 0 ( nurl_str_eq k `ns` ) { = . maps ns ( __mtl_f b t at -1.0 ) } {}
        ? != 0 ( nurl_str_eq k `ni` ) { : f x ( __mtl_f b t at 1.5 ) ? >= x 1.0 { = . m ior x } {} } {}
        ? != 0 ( nurl_str_eq k `d` ) {
            ( _tx_blank b at )
            ? ( _tx_is b at `-halo` ) { = at + at 5 } {}
            = . m alpha ( f_clamp ( __mtl_f b t at 1.0 ) 0.0 1.0 )
        } {}
        ? != 0 ( nurl_str_eq k `tr` ) { = . m alpha ( f_clamp - 1.0 ( __mtl_f b t at 0.0 ) 0.0 1.0 ) } {}
        ? != 0 ( nurl_str_eq k `pr` ) { = . m rough ( f_clamp ( __mtl_f b t at 0.5 ) 0.0 1.0 ) = . maps has_pr T } {}
        ? != 0 ( nurl_str_eq k `pm` ) { = . m metallic ( f_clamp ( __mtl_f b t at 0.0 ) 0.0 1.0 ) = . maps has_pm T } {}
        ? != 0 ( nurl_str_eq k `pc` ) { = . m coat ( f_clamp ( __mtl_f b t at 0.0 ) 0.0 1.0 ) } {}
        ? != 0 ( nurl_str_eq k `pcr` ) { = . m coat_rough ( f_clamp ( __mtl_f b t at 0.0 ) 0.0 1.0 ) } {}
        ? != 0 ( nurl_str_eq k `ps` ) { = . m sheen ( __mtl_v3 b t at ( v3_zero ) ) } {}
        ? != 0 ( nurl_str_eq k `aniso` ) { = . m aniso ( f_clamp ( __mtl_f b t at 0.0 ) -1.0 1.0 ) } {}
        ? != 0 ( nurl_str_eq k `illum` ) {
            // glass, and what light goes through bent
            : i how ( _tx_int b at )
            ? | | == how 4 == how 6 == how 7 { = . m transmit 1.0 } {}
        } {}
        = at ( _tx_next_line b at )
    }
    ( __finish sc pics m maps mats )
}

// `map_… [options] file`: the options say how the picture lies.
@ __map s k ( Slice u ) b TxTens t inout i at Around around inout Scene sc inout Pics pics inout Material m inout MtlMaps maps → v {
    : ~ TexRef r ( tex_none )
    : ~ b clamp F
    : ~ f strength 1.0
    ~ T {
        ( _tx_blank b at )
        ? & == ( slice_byte b at ) 45 > ( slice_byte b + at 1 ) 57 {} { break }
        // bounded: one word of the file at a time
        : String o ( _tx_string ( _tx_word b at ) )
        : s op ( string_data o )
        ? | | != 0 ( nurl_str_eq op `-s` ) != 0 ( nurl_str_eq op `-o` ) != 0 ( nurl_str_eq op `-t` ) {
            : V3 x ( __upto3 b t at ? != 0 ( nurl_str_eq op `-s` ) 1.0 0.0 )
            ? != 0 ( nurl_str_eq op `-s` ) { = . r su . x x = . r sv . x y } {}
            ? != 0 ( nurl_str_eq op `-o` ) { = . r ou . x x = . r ov . x y } {}
        } ? != 0 ( nurl_str_eq op `-bm` ) { = strength ( __mtl_f b t at 1.0 ) } ? != 0 ( nurl_str_eq op `-mm` ) {
            : f _a ( _tx_num b t at )
            : f _b ( _tx_num b t at )
        } ? != 0 ( nurl_str_eq op `-clamp` ) { = clamp ( _tx_eq ( _tx_word b at ) `on` ) } { : ( Slice u ) _w ( _tx_word b at ) }
    }
    // bounded: one line of the file at a time
    : String name ( _tx_string ( _tx_rest b at ) )
    ? == 0 ( string_len name ) { ^ } {}
    // (v runs the other way in the file)
    = . r ov - - 1.0 . r sv . r ov
    ? & == . r sv 1.0 == . r ov 0.0 { = . r ov 0.0 } {}
    : b color | != 0 ( nurl_str_eq k `map_kd` ) != 0 ( nurl_str_eq k `map_ke` )
    : b used | color | | | | | | != 0 ( nurl_str_eq k `map_pr` ) != 0 ( nurl_str_eq k `map_pm` ) != 0 ( nurl_str_eq k `map_d` ) != 0 ( nurl_str_eq k `map_bump` ) != 0 ( nurl_str_eq k `bump` ) != 0 ( nurl_str_eq k `norm` ) | != 0 ( nurl_str_eq k `map_kn` ) | != 0 ( nurl_str_eq k `map_rma` ) != 0 ( nurl_str_eq k `map_orm` )
    ? used {} { ^ }
    = . r tex ( _pics_texture pics sc around ( string_data name ) color )
    ? < . r tex 0 { ^ } {}
    ? clamp { = . r tex ( _pics_clamped pics sc . r tex ) } {}
    ? < . r tex 0 { ^ } {}
    ? != 0 ( nurl_str_eq k `map_kd` ) { = . maps color r } ? != 0 ( nurl_str_eq k `map_ke` ) { = . maps emit r } ? != 0 ( nurl_str_eq k `map_pr` ) { = . maps rough r } ? != 0 ( nurl_str_eq k `map_pm` ) { = . maps metal r } ? != 0 ( nurl_str_eq k `map_d` ) { = . maps alpha r } ? | != 0 ( nurl_str_eq k `map_rma` ) != 0 ( nurl_str_eq k `map_orm` ) { = . maps rough r = . maps metal r } {
        = . maps normal r
        = . m nrm_scale strength
        = . maps height | != 0 ( nurl_str_eq k `bump` ) != 0 ( nurl_str_eq k `map_bump` )
    }
}

@ __upto3 ( Slice u ) b TxTens t inout i at f or → V3 {
    : f x ( _tx_num b t at )
    ? == x x {} { ^ ( v3_all or ) }
    : f y ( _tx_num b t at )
    ? == y y {} { ^ @ V3 { x or or } }
    : f z ( _tx_num b t at )
    ^ @ V3 { x y ? == z z z or }
}

// Are two textures the same picture, one read as colours and one as numbers?
@ __one_picture Scene sc i a i b2 → b {
    ^ ?? ( vec_get [Texture] . sc textures b2 ) {
        T y → {
            : Texture x ( vec_at [Texture] . sc textures a )
            & & ( string_eq . x name . y name ) == . . x img width . . y img width ( slice_bytes_eq ( slice_from_vec [u] . . x img data ) ( slice_from_vec [u] . . y img data ) )
        }
        F → F
    }
}

@ __ref3 TexRef a TexRef b2 TexRef c → ( Vec TexRef ) {
    : ( Vec TexRef ) v ( vec_new [TexRef] )
    ( vec_push [TexRef] v a ) ( vec_push [TexRef] v b2 ) ( vec_push [TexRef] v c )
    ^ v
}

@ __int3 i a i b2 i c → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v a ) ( vec_push [i] v b2 ) ( vec_push [i] v c )
    ^ v
}

@ __finish inout Scene sc inout Pics pics Material m0 MtlMaps maps inout ( Dict i ) mats → v {
    ? . maps is_new {} { ^ }
    : i had ?? ( dict_get [i] mats ( string_data . m0 name ) ) { T v → v F → -1 }
    ? >= had 0 { ^ } {}
    // bounded: one for each material of the file
    : ~ Material m ( mem_dup m0 )
    ? & ! . maps has_pr >= . maps ns 0.0 { = . m rough ( f_clamp ( float_sqrt / 2.0 + . maps ns 2.0 ) 0.0 1.0 ) } {}
    = . m base_tex . maps color
    = . m emit_tex . maps emit
    = . m nrm_tex . maps normal
    // light through a picture alone is as bright as the picture
    ? & >= . . maps emit tex 0 ! . maps has_ke { = . m emit ( v3_all 1.0 ) } {}
    ? & . maps height >= . . maps normal tex 0 { = . . m nrm_tex tex ( _pics_bump pics sc . . maps normal tex ) } {}
    // roughness and metalness, each a picture of its own, are one here: green
    // and blue
    : TexRef r . maps rough
    : TexRef e . maps metal
    ? | >= . r tex 0 >= . e tex 0 {
        : b one & & == . r tex . e tex . ( _pic_lay r e ) plain ! ( _pics_is_grey pics sc . r tex )
        = . m mr_tex ? one r ( _pics_joined pics sc ( string_data . m name ) ( __ref3 ( tex_none ) r e ) ( __int3 0 0 0 ) ( __int3 0 255 255 ) F )
        ? >= . . m mr_tex tex 0 {
            ? & >= . r tex 0 ! . maps has_pr { = . m rough 1.0 } {}
            ? & >= . e tex 0 ! . maps has_pm { = . m metallic 1.0 } {}
        } {}
    } {}
    // what is see-through by a picture has it in the colour's fourth channel
    // (one of colours whose own fourth channel says that all is there says so; a
    // grey one with such a channel is a picture of coverage all the same)
    : b whole ? < . . maps alpha tex 0 F & ( _pics_whole pics sc . . maps alpha tex ) | ! ( _pics_is_grey pics sc . . maps alpha tex ) ( __one_picture sc . . maps alpha tex . . maps color tex )
    ? & >= . . maps alpha tex 0 ! whole {
        : TexRef c . maps color
        : i cover ( _pics_cover pics sc . . maps alpha tex )
        : ( Vec TexRef ) from ( __ref3 c c c )
        ( vec_push [TexRef] from . maps alpha )
        : ( Vec i ) channel ( __int3 0 1 2 )
        ( vec_push [i] channel ? >= cover 0 3 0 )
        : ( Vec i ) or ( __int3 255 255 255 )
        ( vec_push [i] or 255 )
        : TexRef both ( _pics_joined pics sc ( string_data . m name ) from channel or T )
        ? >= . both tex 0 {
            = . m base_tex both
            = . m mode @ AlphaMode { Blend }
        } {}
    } {}
    ? < . m alpha 1.0 { ? > . m transmit 0.0 { = . m alpha 1.0 } { = . m mode @ AlphaMode { Blend } } } {}
    // bounded: one name
    : String name ( string_clone . m name )
    : ~ i k - -2 had
    ? < k 0 { = k ( scene_material sc m ) } { ( vec_put [Material] . sc materials k m ) }
    : b _s ( dict_set [i] mats ( string_data name ) k )
}
