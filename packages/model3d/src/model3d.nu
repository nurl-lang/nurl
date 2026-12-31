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
$ `stdlib/ext/env.nu`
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

// Where a text begins: behind the mark of UTF-8, if it has one.
@ __text_from ( Slice u ) b → i { ^ ? & & == ( slice_byte b 0 ) 239 == ( slice_byte b 1 ) 187 == ( slice_byte b 2 ) 191 3 0 }

// Does a line of the text begin as one of an OBJ does?
@ __like_obj ( Slice u ) b → b {
    : i n ( slice_len [u] b )
    : ~ i at ( __text_from b )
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
    // bounded: one name, of at most 65,535 bytes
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
    : ~ i at ( __text_from b )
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
    // bounded: where the model lies, once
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
// beside it, whose names begin with `name` (what cannot stand in a file's name or
// means something else there as %XX).
@ model_write Scene sc s ext s model → !ModelFiles String {
    : String stem ( _beside_stem model )
    : s name ( string_data stem )
    : String e ( __ext ext )
    ? ( __is e `glb` ) { ^ ( __alone ( gltf_glb sc ) ) } {}
    ? ( __is e `gltf` ) {
        : ~ String bin ( string_from name )
        ( string_push_str bin `.bin` )
        ?? ( gltf_pair sc ( string_data bin ) ) {
            T p → {
                : ( Vec SideFile ) beside ( vec_new [SideFile] )
                // bounded: what is written
                ? > ( vec_len [u] . p bin ) 0 { ( vec_push [SideFile] beside @ SideFile { bin ( mem_dup . p bin ) } ) } {}
                // bounded: what is written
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
        : ~ String dir ( string_from name )
        ( string_push_str dir `_textures/` )
        ?? ( usda_write sc ( string_data dir ) ) {
            // bounded: what is written
            T text → { ^ @ !ModelFiles String { T @ ModelFiles { ( slice_to_vec [u] ( string_bytes text ) ) ( usda_pictures sc ( string_data dir ) ) } } }
            F w → { ^ @ !ModelFiles String { F w } }
        }
    } {}
    : ~ String w ( string_from `no format is written for the extension '` )
    ( string_append w e )
    ( string_push_str w `' (glb gltf obj stl ply splat 3mf usda usdz)` )
    ^ @ !ModelFiles String { F w }
}

@ __no_way s what s path → !v String {
    : ~ String w ( string_from what )
    ( string_push_str w path )
    ^ @ !v String { F w }
}

// A file on its way: whole in `part`, which is to become `to`. It waits in a new
// directory `room` beside it that is its owner's alone: nobody reads it before it
// has its place, and nothing that was put there leads it elsewhere. On Windows a
// file keeps the access list it was made with when it moves, so there a new one is
// made beside `to` (`room` is empty): others may do with it what the folder lets
// them. One that takes another's place goes by the room there too: at worst fewer may
// read it than before, never more.
// An empty `part`: `to` is no plain file (a link, a pipe) and is written where it is.
: Staged { String room String part String to }

// (Windows sets this for every process, nothing else does)
@ __on_windows → b { ^ ?? ( env_get `OS` ) { T e → ( string_eq e ( string_from `Windows_NT` ) ) F _ → F } }

@ __stage s path ( Vec u ) bytes inout ( Vec Staged ) all → !v String {
    : ~ i mode -1
    : ~ i group -1
    ?? ( fs_lstat path ) {
        T st → {
            ? ( stat_is_file st ) {} { ( vec_push [Staged] all @ Staged { ( string_new ) ( string_new ) ( string_from path ) } ) ^ @ !v String { T 0 } }
            // (one that may not be written to is not to be put aside either)
            ?? ( file_append path ) { T _ → {} F _ → { ^ ( __no_way `cannot write ` path ) } }
            = mode ( stat_mode_bits st )
            = group . st gid
        }
        F _ → {}
    }
    : String dir ( path_dirname path )
    : b beside & < mode 0 ( __on_windows )
    : String made ?? ? beside ( fs_tempfile ( string_data dir ) `.model3d-` ) ( fs_tempdir ( string_data dir ) `.model3d-` ) { T d → d F _ → { ^ ( __no_way `cannot write ` path ) } }
    // bounded: one path
    : String part ? beside ( string_clone made ) ( path_join ( string_data made ) `model` )
    : String room ? beside ( string_new ) made
    // bounded: one path
    ( vec_push [Staged] all @ Staged { room ( string_clone part ) ( string_from path ) } )
    ?? ( write_file_bytes ( string_data part ) bytes ) { T _ → {} F _ → { ^ ( __no_way `cannot write ` path ) } }
    // (rights are a group's: first it is that of the file before, and where it cannot be,
    // nobody but the owner gets any: a list that is gone may have kept somebody out)
    ? >= mode 0 {
        : b ours ?? ( fs_lstat ( string_data part ) ) { T st → | == . st gid group ?? ( fs_set_owner ( string_data part ) -1 group F ) { T _ → T F _ → F } F _ → F }
        ? ours { ?? ( fs_copy_acl path ( string_data part ) ) { T _ → {} F _ → { ^ ( __no_way `cannot keep who may read ` path ) } } } { = mode & mode ~ 63 }
    } {}
    : b same ?? ( fs_lstat ( string_data part ) ) { T st → | < mode 0 == mode ( stat_mode_bits st ) F _ → F }
    ? same {} { ?? ( set_permissions ( string_data part ) mode ) { T _ → {} F _ → { ^ ( __no_way `cannot keep who may read ` path ) } } }
    ^ @ !v String { T 0 }
}

// What is left of them goes; a file that has its place stays there.
@ __forget ( Vec Staged ) all → v { ~ x all { ? > ( string_len . x room ) 0 { : !v IoErr _d ( dir_remove_all ( string_data . x room ) ) } { ? > ( string_len . x part ) 0 { : !v IoErr _d ( file_delete ( string_data . x part ) ) } {} } } }

@ model_save Scene sc s path → !v String {
    : String ext ( path_extension path )
    : String base ( path_basename path )
    : i cut - - ( string_len base ) ( string_len ( __ext ( string_data ext ) ) ) 1
    // bounded: one path
    : String name ? > cut 0 ( string_substr base 0 cut ) ( string_clone base )
    ?? ( model_write sc ( string_data ext ) ( string_data name ) ) {
        T w → {
            : String dir ( path_dirname path )
            // all of it is written before any of it takes the place of what was
            // there: a disk that is full, or a file that may not be written to,
            // leaves a model and its companions as they were
            : ~ ( Vec Staged ) all ( vec_new [Staged] )
            ~ f . w beside {
                : String to ( path_join ( string_data dir ) ( string_data . f name ) )
                ?? ( dir_create_all ( string_data ( path_dirname ( string_data to ) ) ) ) {
                    T _ → {}
                    F _ → { ( __forget all ) ^ ( __no_way `cannot make the directory of ` ( string_data to ) ) }
                }
                ?? ( __stage ( string_data to ) . f bytes all ) { T _ → {} F e → { ( __forget all ) ^ @ !v String { F e } } }
            }
            ?? ( __stage path . w own all ) { T _ → {} F e → { ( __forget all ) ^ @ !v String { F e } } }
            // (what the model names is there before the model is)
            : ~ i k 0
            ~ x all {
                : b beside < k ( vec_len [SideFile] . w beside )
                : !v IoErr done ? > ( string_len . x part ) 0 ( fs_rename ( string_data . x part ) ( string_data . x to ) ) ( write_file_bytes ( string_data . x to ) ? beside . ( vec_at [SideFile] . w beside k ) bytes . w own )
                ?? done { T _ → {} F _ → { ( __forget all ) ^ ( __no_way `cannot write ` ( string_data . x to ) ) } }
                = k + k 1
            }
            ( __forget all )
            ^ @ !v String { T 0 }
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

// Does the part turn its normal map's hollows by tangents of its own, other than
// those that follow from its texture coordinates?
@ __own_tangents Scene sc Part p → b {
    : i n ( part_vertices p )
    ? | == n 0 != ( vec_len [f32] . p tan ) * 4 n { ^ F } {}
    : b used ?? ( vec_get [Material] . sc materials . p material ) { T m → | >= . . m nrm_tex tex 0 != . m aniso 0.0 F → F }
    ? used {} { ^ F }
    // bounded: a part of a scene, to write it: one at a time
    : ~ Part q ( mem_dup p )
    ( vec_clear [f32] . q tan )
    ( part_make_tangents q )
    ? != ( vec_len [f32] . q tan ) * 4 n { ^ T } {}
    : ~ i k 0
    ~ < k n {
        : ~ f along 0.0
        : ~ i c 0
        ~ < c 3 { = along + along * # f ( vec_at [f32] . p tan + * 4 k c ) # f ( vec_at [f32] . q tan + * 4 k c ) = c + c 1 }
        // (eight degrees: what two ways to work them out may differ by)
        ? | < along 0.99 < * # f ( vec_at [f32] . p tan + * 4 k 3 ) # f ( vec_at [f32] . q tan + * 4 k 3 ) 0.0 { ^ T } {}
        = k + k 1
    }
    ^ F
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
    : ~ i solid 0
    : ~ i coloured 0
    : ~ i sheer 0
    : ~ i dyed 0
    : ~ i shaded 0
    : ~ i mapped 0
    : ~ i twice 0
    : ~ i leaning 0
    : ~ i dressed 0
    : ~ i targets 0
    ~ m . sc meshes {
        = targets + targets ( _mesh_targets m )
        ~ p . m parts {
            ? == 0 ( vec_len [u32] . p idx ) { = clouds + clouds 1 } { = solid + solid 1 }
            ? > ( vec_len [f32] . p col ) 0 {
                = coloured + coloured 1
                ? ( __shines_through . p col ) { = sheer + sheer 1 } {}
                ? >= . p material 0 { = dyed + dyed 1 } {}
            } {}
            ? | obj usd { ? ( __own_tangents sc p ) { = leaning + leaning 1 } {} } {}
            ? & == 0 ( vec_len [u32] . p idx ) > + ( vec_len [f32] . p nrm ) ( vec_len [f32] . p uv ) 0 { = dressed + dressed 1 } {}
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
    ? & ply > solid 0 { ( __lose o clouds `clouds of points (loose corners of the mesh)` ) } {}
    ? spl { ( __lose o fine `sets of splats' colours by direction` ) } {}
    ? ( __is e `stl` ) { ( __lose o coloured `parts with colours` ) } {}
    ? obj {
        ( __lose o sheer `parts with colours that let light through` )
        ( __lose o dressed `clouds of points with normals or texture coordinates` )
    } {}
    ? | obj usd { ( __lose o leaning `parts with tangents of their own` ) } {}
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
    ? | obj | mf usd { ( __materials_lost o sc obj mf ) } {}
    ? ! | gl | usd mf { ( __lose o ( __unseen sc ) `hidden nodes` ) } {}
    ( __lose o ( vec_len [Volume] . sc volumes ) `volumes` )
    ( __lose o ( vec_len [Ground] . sc grounds ) `grounds` )
    // (of skies USD takes one that is a colour and nothing else)
    : Sky k . sc sky
    : b more | | . k physical > ( vec_len [f32] . k picture ) 0 | > . . k clouds cover 0.0 > . . k mist density 0.0
    ? | more & ! usd > ( v3_len . k color ) 0.0 { ( __lose o 1 `sky` ) } {}
    ^ o
}

// Nodes that show something and are not to be seen.
@ __unseen Scene sc → i {
    : ~ i n 0
    ~ x . sc nodes { ? & . x hidden | >= . x mesh 0 >= . x splats 0 { = n + n 1 } {} }
    ^ n
}

@ __one b x → i { ^ ? x 1 0 }

// What an OBJ's, a 3MF's or (neither) a USD's materials have no place for. A
// 3MF has a colour, its coverage, metal and roughness; its textures are told of
// elsewhere.
@ __materials_lost inout String o Scene sc b obj b mf → v {
    : b usd ! | obj mf
    : ~ i cut 0
    : ~ i glass 0
    : ~ i absorb 0
    : ~ i film 0
    : ~ i shade 0
    : ~ i sides 0
    : ~ i lit 0
    : ~ i through 0
    : ~ i glow 0
    : ~ i coat 0
    : ~ i cloth 0
    : ~ i brushed 0
    : ~ i shine 0
    : ~ i bend 0
    // bounded: one for each texture of the scene
    : ( Vec b ) turned ( vec_zeroed [b] ( vec_len [Texture] . sc textures ) )
    // bounded: one for each texture of the scene
    : ( Vec b ) used ( vec_zeroed [b] ( vec_len [Texture] . sc textures ) )
    ~ m . sc materials {
        = cut + cut ?? . m mode { Mask → 1 _ → 0 }
        // (an OBJ knows glass or none)
        = glass + glass ( __one ? obj | & > . m transmit 0.0 < . m transmit 1.0 >= . . m transmit_tex tex 0 > . m transmit 0.0 )
        = absorb + absorb ( __one > ( v3_len . m absorb ) 0.0 )
        = film + film ( __one & . m thin > . m transmit 0.0 )
        = shade + shade ( __one >= . . m occ_tex tex 0 )
        = sides + sides ( __one . m two_sided )
        = lit + lit ( __one . m unlit )
        = through + through ( __one > . m through 0.0 )
        = glow + glow ( __one > ( v3_len . m emit ) 0.0 )
        = coat + coat ( __one > . m coat 0.0 )
        = cloth + cloth ( __one > ( v3_len . m sheen ) 0.0 )
        = brushed + brushed ( __one != . m aniso 0.0 )
        = shine + shine ( __one | != . m spec 1.0 > ( v3_dist . m spec_tint ( v3_all 1.0 ) ) 0.0 )
        = bend + bend ( __one != . m ior 1.5 )
        ? mf {} { ( __look . m base_tex used turned ) ( __look . m mr_tex used turned ) ( __look . m nrm_tex used turned ) ( __look . m emit_tex used turned ) }
        ? usd { ( __look . m occ_tex used turned ) } {}
    }
    ? usd {} { ( __lose o cut `materials with cut-out edges (they blend)` ) }
    ( __lose o glass ? obj `materials that let part of the light through (all or none)` ? usd `materials that let light through (they are less there)` `materials that let light through` )
    ( __lose o absorb `materials that take light inside` )
    ? obj { ( __lose o film `materials as thin as a film` ) ( __lose o shade `pictures of shade` ) } {}
    ? usd {} { ( __lose o sides `materials seen from both sides` ) }
    ( __lose o lit `materials without light` )
    ( __lose o through `materials that let light shine through them` )
    ? mf {
        ( __lose o glow `materials that shine` )
        ( __lose o coat `materials with a coat` )
        ( __lose o bend `materials that bend light their own way` )
    } {}
    ? obj {} {
        ( __lose o cloth `materials with a sheen` )
        ( __lose o brushed `materials that shine along one way` )
        ( __lose o shine `materials that shine more, less or in a colour` )
    }
    ? mf { ^ } {}
    : ~ i slant 0
    : ~ i edges 0
    : ~ i coarse 0
    : ~ i k 0
    ~ t . sc textures {
        ? ( vec_at [b] turned k ) { = slant + slant 1 } {}
        ? ( vec_at [b] used k ) {
            : i u ( __way . t wrap_u )
            : i v ( __way . t wrap_v )
            = edges + edges ( __one | | == u 1 == v 1 != u v )
            = coarse + coarse ( __one . t nearest )
        } {}
        = k + k 1
    }
    ? obj { ( __lose o slant `textures that lie turned` ) ( __lose o edges `textures that mirror, or end one way only` ) } {}
    ( __lose o coarse `textures shown pixel by pixel` )
}

// 0: over and over, 1: mirrored, 2: held at the edge.
@ __way Wrap x → i { ^ ?? x { Repeat → 0 Mirror → 1 Clamp → 2 } }

@ __look TexRef r ( Vec b ) used ( Vec b ) turned → v {
    ? | < . r tex 0 >= . r tex ( vec_len [b] used ) { ^ } {}
    ( vec_put [b] used . r tex T )
    ? != . r rot 0.0 { ( vec_put [b] turned . r tex T ) } {}
}

// Is there a colour whose fourth number is not 1?
@ __shines_through ( Vec f32 ) col → b {
    : ~ i k 3
    ~ < k ( vec_len [f32] col ) { ? != # f ( vec_at [f32] col k ) 1.0 { ^ T } {} = k + k 4 }
    ^ F
}
