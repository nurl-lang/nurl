// model3d/mtl.nu — the materials of an OBJ, with the physically based keys that
// most writers add (Pr Pm Pc Pcr Ps aniso, map_Pr map_Pm norm, Ke).
//
// An old material has a shininess where a new one has a roughness: the one is
// made of the other, r = √(2 / (Ns + 2)).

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
: MtlMaps { TexRef color TexRef rough TexRef metal TexRef normal TexRef emit TexRef alpha b height b is_new f ns b has_pr }

@ __no_maps → MtlMaps { ^ @ MtlMaps { ( tex_none ) ( tex_none ) ( tex_none ) ( tex_none ) ( tex_none ) ( tex_none ) F F -1.0 F } }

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

@ _mtl_read ( Slice u ) b Around around inout Scene sc inout ( Dict i ) mats → v {
    : TxTens t ( _tx_tens )
    : i n ( slice_len [u] b )
    : ~ Pics pics ( _pics_new )
    : ~ Material m ( material_new `` ( v3_all 0.8 ) 0.0 0.5 )
    : ~ MtlMaps maps ( __no_maps )
    : ~ i at 0
    ~ < at n {
        : ( Slice u ) w ( _tx_word b at )
        : String key ( string_to_lower ( _tx_string w ) )
        : s k ( string_data key )
        ? != 0 ( nurl_str_eq k `newmtl` ) {
            ( __finish sc m maps mats )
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
        ? != 0 ( nurl_str_eq k `ke` ) { = . m emit ( __mtl_v3 b t at . m emit ) } {}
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
        ? != 0 ( nurl_str_eq k `pm` ) { = . m metallic ( f_clamp ( __mtl_f b t at 0.0 ) 0.0 1.0 ) } {}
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
    ( __finish sc m maps mats )
}

// `map_… [options] file`: the options say how the picture lies.
@ __map s k ( Slice u ) b TxTens t inout i at Around around inout Scene sc inout Pics pics inout Material m inout MtlMaps maps → v {
    : ~ TexRef r ( tex_none )
    : ~ b clamp F
    : ~ f strength 1.0
    ~ T {
        ( _tx_blank b at )
        ? & == ( slice_byte b at ) 45 > ( slice_byte b + at 1 ) 57 {} { break }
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
    ? clamp {
        : ~ Texture x ( mem_dup ( vec_at [Texture] . sc textures . r tex ) )
        = . x wrap_u @ Wrap { Clamp }
        = . x wrap_v @ Wrap { Clamp }
        ( vec_put [Texture] . sc textures . r tex x )
    } {}
    ? != 0 ( nurl_str_eq k `map_kd` ) { = . maps color r } ? != 0 ( nurl_str_eq k `map_ke` ) { = . maps emit r } ? != 0 ( nurl_str_eq k `map_pr` ) { = . maps rough r } ? != 0 ( nurl_str_eq k `map_pm` ) { = . maps metal r } ? != 0 ( nurl_str_eq k `map_d` ) { = . maps alpha r } ? | != 0 ( nurl_str_eq k `map_rma` ) != 0 ( nurl_str_eq k `map_orm` ) { = . maps rough r = . maps metal r } {
        = . maps normal r
        = . m nrm_scale strength
        = . maps height & | != 0 ( nurl_str_eq k `bump` ) != 0 ( nurl_str_eq k `map_bump` ) ( _pic_is_grey . ( vec_at [Texture] . sc textures . r tex ) img )
    }
}

@ __upto3 ( Slice u ) b TxTens t inout i at f or → V3 {
    : f x ( _tx_num b t at )
    ? == x x {} { ^ ( v3_all or ) }
    : f y ( _tx_num b t at )
    ? == y y {} { ^ @ V3 { x ? == or 1.0 x or or } }
    : f z ( _tx_num b t at )
    ^ @ V3 { x y ? == z z z or }
}

@ __texture_of Scene sc i t → Texture { ^ ( mem_dup ( vec_at [Texture] . sc textures t ) ) }

@ __finish inout Scene sc Material m0 MtlMaps maps inout ( Dict i ) mats → v {
    ? . maps is_new {} { ^ }
    ? ( dict_has [i] mats ( string_data . m0 name ) ) { ^ } {}
    : ~ Material m ( mem_dup m0 )
    ? & ! . maps has_pr >= . maps ns 0.0 { = . m rough ( f_clamp ( float_sqrt / 2.0 + . maps ns 2.0 ) 0.0 1.0 ) } {}
    = . m base_tex . maps color
    = . m emit_tex . maps emit
    = . m nrm_tex . maps normal
    // light through a picture alone is as bright as the picture
    ? & >= . . maps emit tex 0 == 0.0 ( v3_len . m emit ) { = . m emit ( v3_all 1.0 ) } {}
    ? & . maps height >= . . maps normal tex 0 {
        : Texture h ( __texture_of sc . . maps normal tex )
        : ~ Texture x ( texture_new ( string_data . h name ) ( _pic_normals . h img 2.0 ) F )
        = . x wrap_u . h wrap_u
        = . x wrap_v . h wrap_v
        = . . m nrm_tex tex ( scene_texture sc x )
    } {}
    // roughness and metalness, each a picture of its own, are one here: green
    // and blue
    : TexRef r . maps rough
    : TexRef e . maps metal
    ? | >= . r tex 0 >= . e tex 0 {
        ? >= . r tex 0 { ? . maps has_pr {} { = . m rough 1.0 } } {}
        ? & >= . e tex 0 == . m metallic 0.0 { = . m metallic 1.0 } {}
        = . m mr_tex ? >= . r tex 0 r e
        : b one & == . r tex . e tex ! ( _pic_is_grey . ( vec_at [Texture] . sc textures . r tex ) img )
        ? one {} {
            : ( Vec i ) from ( vec_new [i] )
            ( vec_push [i] from -1 ) ( vec_push [i] from . r tex ) ( vec_push [i] from . e tex )
            : ( Vec i ) channel ( vec_zeroed [i] 3 )
            : ( Vec i ) or ( vec_new [i] )
            ( vec_push [i] or 0 ) ( vec_push [i] or 255 ) ( vec_push [i] or 255 )
            : Image im ( _pic_joined sc from channel or )
            = . . m mr_tex tex ( scene_texture sc ( texture_new ( string_data . m name ) im F ) )
        }
    } {}
    // what is see-through by a picture has it in the colour's fourth channel
    ? >= . . maps alpha tex 0 {
        : Image cover . ( vec_at [Texture] . sc textures . . maps alpha tex ) img
        : i c . . maps color tex
        : b own & == . cover channels 4 ! ( __opaque cover )
        : ( Vec i ) from ( vec_new [i] )
        ( vec_push [i] from c ) ( vec_push [i] from c ) ( vec_push [i] from c ) ( vec_push [i] from . . maps alpha tex )
        : ( Vec i ) channel ( vec_new [i] )
        : b grey ? >= c 0 < . . ( vec_at [Texture] . sc textures c ) img channels 3 T
        ( vec_push [i] channel 0 ) ( vec_push [i] channel ? grey 0 1 ) ( vec_push [i] channel ? grey 0 2 ) ( vec_push [i] channel ? own 3 0 )
        : ( Vec i ) or ( vec_new [i] )
        ( vec_push [i] or 255 ) ( vec_push [i] or 255 ) ( vec_push [i] or 255 ) ( vec_push [i] or 255 )
        : Image im ( _pic_joined sc from channel or )
        ? < c 0 { = . m base_tex . maps alpha } {}
        = . . m base_tex tex ( scene_texture sc ( texture_new ( string_data . m name ) im T ) )
        = . m mode @ AlphaMode { Blend }
    } {}
    ? < . m alpha 1.0 { ? > . m transmit 0.0 { = . m alpha 1.0 } { = . m mode @ AlphaMode { Blend } } } {}
    : String name ( string_clone . m name )
    : i k ( scene_material sc m )
    : b _s ( dict_set [i] mats ( string_data name ) k )
}

@ __opaque Image im → b {
    : ( Slice u ) d ( slice_from_vec [u] . im data )
    : ~ i k 3
    ~ < k ( slice_len [u] d ) { ? != ( slice_byte d k ) 255 { ^ F } {} = k + k 4 }
    ^ T
}
