// model3d/model3d.nu — 3-D model files, read into a scene3d scene and written
// from one.
//
//   ( model_load path )                → ! Scene String
//   ( model_read bytes ext around )    → ! Scene String   from memory
//   ( model_save scene path )          → ! v String       by the extension
//   ( model_write scene ext name )     → ! ModelFiles String   in memory
//   ( model_kind bytes ext )           → s                 `glTF`, `OBJ`, …; `` for
//                                                          none that is known
//   ( model_lost scene ext )           → String            what the format has no
//                                                          place for; empty: nothing
//
// What a file is, its bytes say; the extension decides only where they do not:
// between a text of numbers and another, and for .splat, which has no mark.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `textscan.nu`
$ `gltf_read.nu`
$ `gltf_write.nu`
$ `obj.nu`
$ `obj_write.nu`
$ `stl.nu`
$ `ply3.nu`
$ `splat.nu`
$ `threemf.nu`
$ `threemf_write.nu`
$ `dae.nu`
$ `fbx.nu`
$ `usd.nu`
$ `usd_write.nu`

@ __has ( Slice u ) b s what → b { ^ >= ( slice_find_bytes b 0 ( slice_of_str what ) ) 0 }

// An extension without its dot, in small letters.
@ __ext s ext → String {
    : String low ( string_to_lower ( string_from ext ) )
    ^ ? ( string_starts_with low `.` ) ( string_substr low 1 - ( string_len low ) 1 ) low
}

@ __is String a s b2 → b { ^ != 0 ( nurl_str_eq ( string_data a ) b2 ) }

// Does a line of the text begin as one of an OBJ does?
@ __like_obj ( Slice u ) b → b {
    : i n ( slice_len [u] b )
    : ~ i at 0
    ~ < at n {
        ( _tx_space b at )
        : i c ( slice_byte b at )
        : i d ( slice_byte b + at 1 )
        ? == c 0 { ^ F } {}
        ? | | & == c 118 | == d 32 | == d 116 == d 110 ( _tx_is b at `mtllib ` ) ( _tx_is b at `usemtl ` ) { ^ T } {}
        ? | == c 35 & | == c 111 | == c 103 == c 115 == d 32 {} { ^ F }
        = at ( _tx_next_line b at )
    }
    ^ F
}

// Is the first file of a ZIP archive a USD layer? (In a package of one it is.)
@ __first_is_usd ( Slice u ) b → b {
    ? < ( slice_len [u] b ) 30 { ^ F } {}
    : i n ( slice_u16_le b 26 )
    ? > + 30 n ( slice_len [u] b ) { ^ F } {}
    : String name ( string_to_lower ( _tx_string ( slice_window [u] b 30 n ) ) )
    ^ | | ( string_ends_with name `.usd` ) ( string_ends_with name `.usda` ) ( string_ends_with name `.usdc` )
}

@ model_kind ( Slice u ) b s ext → s {
    : String e ( __ext ext )
    : i n ( slice_len [u] b )
    : ( Slice u ) front ( slice_window [u] b 0 ? < n 65536 n 65536 )
    ? ( _tx_is b 0 `glTF` ) { ^ `glTF` } {}
    ? ( _tx_is b 0 `Kaydara FBX Binary` ) { ^ `FBX` } {}
    ? | ( _tx_is b 0 `PXR-USDC` ) ( _tx_is b 0 `#usda` ) { ^ `USD` } {}
    ? & ( _tx_is b 0 `PK` ) == ( slice_byte b 2 ) 3 { ^ ? ( __first_is_usd b ) `USD` `3MF` } {}
    ? & ( _tx_is b 0 `ply` ) <= ( slice_byte b 3 ) 32 { ^ `PLY` } {}
    // (a binary STL may begin with anything)
    ? & >= n 84 == n + 84 * 50 ( _stl_triangles b ) { ^ `STL` } {}
    ? > ( _tx_wide b ) 0 { ^ ? | ( __is e `obj` ) ( __is e `dae` ) ? ( __is e `obj` ) `OBJ` `Collada` `` } {}
    : ~ i at ? & & == ( slice_byte b 0 ) 239 == ( slice_byte b 1 ) 187 == ( slice_byte b 2 ) 191 3 0
    ( _tx_space b at )
    ? & == ( slice_byte b at ) 123 ( __has front `"asset"` ) { ^ `glTF` } {}
    ? & == ( slice_byte b at ) 60 ( __has front `<COLLADA` ) { ^ `Collada` } {}
    ? ( _stl_is_text b ) { ^ `STL` } {}
    ? | ( _tx_is b at `; FBX` ) & == ( slice_byte b at ) 59 ( __has front `FBXHeaderExtension` ) { ^ `FBX` } {}
    // the text or the numbers of what has no mark
    ? ( __is e `splat` ) { ^ `splat` } {}
    ? | ( __is e `gltf` ) ( __is e `glb` ) { ^ `glTF` } {}
    ? ( __is e `obj` ) { ^ `OBJ` } {}
    ? ( __is e `stl` ) { ^ `STL` } {}
    ? ( __is e `dae` ) { ^ `Collada` } {}
    ? ( __is e `fbx` ) { ^ `FBX` } {}
    ? ( __like_obj b ) { ^ `OBJ` } {}
    ^ ``
}

@ __no s why → !Scene String { ^ @ !Scene String { F ( string_from why ) } }

@ model_read ( Slice u ) b s ext Around around → !Scene String {
    ? == 0 ( slice_len [u] b ) { ^ ( __no `the file is empty` ) } {}
    : s kind ( model_kind b ext )
    ? != 0 ( nurl_str_eq kind `glTF` ) { ^ ( gltf_read b around ) } {}
    ? != 0 ( nurl_str_eq kind `OBJ` ) { ^ ( obj_read b around ) } {}
    ? != 0 ( nurl_str_eq kind `STL` ) { ^ ( stl_read b ) } {}
    ? != 0 ( nurl_str_eq kind `PLY` ) { ^ ( ply3_read_around b around ) } {}
    ? != 0 ( nurl_str_eq kind `splat` ) { ^ ( splat_read b ) } {}
    ? != 0 ( nurl_str_eq kind `3MF` ) { ^ ( threemf_read b ) } {}
    ? != 0 ( nurl_str_eq kind `Collada` ) { ^ ( dae_read b around ) } {}
    ? != 0 ( nurl_str_eq kind `FBX` ) { ^ ( fbx_read b around ) } {}
    ? != 0 ( nurl_str_eq kind `USD` ) { ^ ( usd_read b ( mem_dup around ) ) } {}
    ^ ( __no `not a model file of a known kind` )
}

@ model_load s path → !Scene String {
    ?? ( read_file_bytes path ) {
        T bytes → {
            : String dir ( path_dirname path )
            : String ext ( path_extension path )
            ^ ( model_read ( slice_from_vec [u] bytes ) ( string_data ext ) ( around_dir ( string_data dir ) ) )
        }
        F _ → {
            : ~ String w ( string_from `cannot read ` )
            ( string_push_str w path )
            ^ @ !Scene String { F w }
        }
    }
}

// ── writing ──

@ __alone sink ! ( Vec u ) String r → !ModelFiles String {
    ?? r {
        T own → { ^ @ !ModelFiles String { T @ ModelFiles { own ( vec_new [SideFile] ) } } }
        F e → { ^ @ !ModelFiles String { F e } }
    }
}

// The files that say `scene` in the format of `ext`: its own, and those that go
// beside it, whose names begin with `name`.
@ model_write Scene sc s ext s name → !ModelFiles String {
    : String e ( __ext ext )
    ? ( __is e `glb` ) { ^ ( __alone ( gltf_glb sc ) ) } {}
    ? ( __is e `gltf` ) {
        : ~ String bin ( string_from name )
        ( string_push_str bin `.bin` )
        ?? ( gltf_pair sc ( string_data bin ) ) {
            T p → {
                : ( Vec SideFile ) beside ( vec_new [SideFile] )
                ? > ( vec_len [u] . p bin ) 0 { ( vec_push [SideFile] beside @ SideFile { bin ( mem_dup . p bin ) } ) } {}
                ^ @ !ModelFiles String { T @ ModelFiles { ( slice_to_vec [u] ( string_bytes . p json ) ) beside } }
            }
            F w → { ^ @ !ModelFiles String { F w } }
        }
    } {}
    ? ( __is e `obj` ) { ^ ( obj_write sc name ) } {}
    ? ( __is e `stl` ) { ^ ( __alone ( stl_write sc ) ) } {}
    ? ( __is e `ply` ) { ^ ( __alone ( ply3_write sc ) ) } {}
    ? ( __is e `splat` ) { ^ ( __alone ( splat_write sc ) ) } {}
    ? ( __is e `3mf` ) { ^ ( __alone ( threemf_write sc ) ) } {}
    ? ( __is e `usdz` ) { ^ ( __alone ( usdz_bytes sc ) ) } {}
    ? ( __is e `usda` ) {
        // (a path stands between two @ there)
        : ~ String dir ( string_replace ( string_from name ) `@` `_` )
        ( string_push_str dir `_textures/` )
        ?? ( usda_write sc ( string_data dir ) ) {
            T text → { ^ @ !ModelFiles String { T @ ModelFiles { ( slice_to_vec [u] ( string_bytes text ) ) ( usda_pictures sc ( string_data dir ) ) } } }
            F w → { ^ @ !ModelFiles String { F w } }
        }
    } {}
    : ~ String w ( string_from `no format is written for the extension '` )
    ( string_append w e )
    ( string_push_str w `' (glb gltf obj stl ply splat 3mf usda usdz)` )
    ^ @ !ModelFiles String { F w }
}

@ __put_file s path ( Vec u ) bytes → !v String {
    ?? ( write_file_bytes path bytes ) {
        T _ → { ^ @ !v String { T 0 } }
        F _ → {
            : ~ String w ( string_from `cannot write ` )
            ( string_push_str w path )
            ^ @ !v String { F w }
        }
    }
}

@ model_save Scene sc s path → !v String {
    : String ext ( path_extension path )
    : String base ( path_basename path )
    : i cut - - ( string_len base ) ( string_len ( __ext ( string_data ext ) ) ) 1
    : String name ? > cut 0 ( string_substr base 0 cut ) ( string_clone base )
    ?? ( model_write sc ( string_data ext ) ( string_data name ) ) {
        T w → {
            : String dir ( path_dirname path )
            // (what the model names is there before the model is)
            ~ f . w beside {
                : String to ( path_join ( string_data dir ) ( string_data . f name ) )
                ?? ( dir_create_all ( string_data ( path_dirname ( string_data to ) ) ) ) {
                    T _ → {}
                    F _ → {
                        : ~ String w0 ( string_from `cannot make the directory of ` )
                        ( string_append w0 to )
                        ^ @ !v String { F w0 }
                    }
                }
                ?? ( __put_file ( string_data to ) . f bytes ) { T _ → {} F e → { ^ @ !v String { F e } } }
            }
            ^ ( __put_file path . w own )
        }
        F e → { ^ @ !v String { F e } }
    }
}

// ── what a format has no place for ──

@ __lose inout String o i n s what → v {
    ? <= n 0 { ^ } {}
    ? > ( string_len o ) 0 { ( string_push_str o `, ` ) } {}
    ( string_push_int o n ) ( string_push_char o 32 ) ( string_push_str o what )
}

@ model_lost Scene sc s ext → String {
    : String e ( __ext ext )
    : ~ String o ( string_new )
    : b gl | ( __is e `glb` ) ( __is e `gltf` )
    : b obj ( __is e `obj` )
    : b mf ( __is e `3mf` )
    : b ply ( __is e `ply` )
    : b spl ( __is e `splat` )
    : b usd | ( __is e `usda` ) ( __is e `usdz` )
    : i splats ( vec_len [Splats] . sc splats )
    : ~ i clouds 0
    : ~ i coloured 0
    : ~ i sheer 0
    : ~ i dyed 0
    : ~ i shaded 0
    : ~ i mapped 0
    : ~ i twice 0
    : ~ i targets 0
    ~ m . sc meshes {
        = targets + targets ( _mesh_targets m )
        ~ p . m parts {
            ? == 0 ( vec_len [u32] . p idx ) { = clouds + clouds 1 } {}
            ? > ( vec_len [f32] . p col ) 0 {
                = coloured + coloured 1
                ? ( __shines_through . p col ) { = sheer + sheer 1 } {}
                ? >= . p material 0 { = dyed + dyed 1 } {}
            } {}
            ? > ( vec_len [f32] . p nrm ) 0 { = shaded + shaded 1 } {}
            ? > ( vec_len [f32] . p uv ) 0 { = mapped + mapped 1 } {}
            ? > ( vec_len [f32] . p uv1 ) 0 { = twice + twice 1 } {}
        }
    }
    : ~ i fine 0
    ~ s0 . sc splats { ? > . s0 degree 0 { = fine + fine 1 } {} }
    ? | | gl usd | obj | ( __is e `stl` ) mf { ( __lose o splats `sets of splats` ) } {}
    ? | spl & ply > splats 0 { ( __lose o ( vec_len [Mesh] . sc meshes ) `meshes` ) } {}
    ? | ( __is e `stl` ) mf { ( __lose o clouds `clouds of points` ) } {}
    ? spl { ( __lose o fine `sets of splats' colours by direction` ) } {}
    ? ( __is e `stl` ) { ( __lose o coloured `parts with colours` ) } {}
    ? obj { ( __lose o sheer `parts with colours that let light through` ) } {}
    ? | ( __is e `stl` ) mf {
        ( __lose o shaded `parts with normals` )
        ( __lose o mapped `parts with texture coordinates` )
    } {}
    ? | | obj ( __is e `stl` ) | mf ply { ( __lose o twice `parts with second texture coordinates` ) } {}
    ? mf { ( __lose o dyed `metal and roughness of parts with colours` ) } {}
    ? | | ( __is e `stl` ) ply spl { ( __lose o ( vec_len [Material] . sc materials ) `materials` ) } {}
    ? mf { ( __lose o ( vec_len [Texture] . sc textures ) `textures` ) } {}
    ? usd { ( __lose o - ( vec_len [Anim] . sc anims ) 1 `animations after the first` ) ( __lose o ( usd_colours_lost sc ) `parts' colours over a texture` ) } {}
    ? ! | gl usd {
        ( __lose o ( vec_len [Camera] . sc cameras ) `cameras` )
        ( __lose o ( vec_len [Light] . sc lights ) `lights` )
        ( __lose o ( vec_len [Anim] . sc anims ) `animations` )
        ( __lose o ( vec_len [Skin] . sc skins ) `skins (bent as they stand)` )
        ( __lose o targets `morph targets (put in as they stand)` )
    } {}
    ( __lose o ( vec_len [Volume] . sc volumes ) `volumes` )
    ( __lose o ( vec_len [Ground] . sc grounds ) `grounds` )
    // (of skies USD takes one that is a colour and nothing else)
    : Sky k . sc sky
    : b more | | . k physical > ( vec_len [f32] . k picture ) 0 | > . . k clouds cover 0.0 > . . k mist density 0.0
    ? | more & ! usd > ( v3_len . k color ) 0.0 { ( __lose o 1 `sky` ) } {}
    ^ o
}

// Is there a colour whose fourth number is not 1?
@ __shines_through ( Vec f32 ) col → b {
    : ~ i k 3
    ~ < k ( vec_len [f32] col ) { ? != # f ( vec_at [f32] col k ) 1.0 { ^ T } {} = k + k 4 }
    ^ F
}
