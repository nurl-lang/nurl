// tests/fbx_dump.nu — an FBX or USD file as numbers, for tests/fbx_usd_check.py
// and for a person: the scene's lists, or with `points T A` where every vertex
// is at the time T of animation A.
//
//   fbx_dump file [points|pointsn|world T A [steps]]

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `src/files.nu`
$ `src/fbx.nu`
$ `src/usd.nu`

@ num String o f x → v { ( string_push_char o 32 ) ( string_push_float o x ) }

@ num3 String o V3 v → v { ( num o . v x ) ( num o . v y ) ( num o . v z ) }

@ int String o i x → v { ( string_push_char o 32 ) ( string_push_int o x ) }

@ line String o → v { ( nurl_println ( string_data o ) ) ( string_clear o ) }

@ tex String o Scene sc s what TexRef r → v {
    ? < . r tex 0 { ^ } {}
    ( string_push_char o 32 ) ( string_push_str o what ) ( string_push_char o 61 )
    : Texture t ( vec_at [Texture] . sc textures . r tex )
    ( string_push_int o . . t img width ) ( string_push_char o 120 ) ( string_push_int o . . t img height ) ( string_push_char o 120 ) ( string_push_int o . . t img channels )
}

@ lists Scene sc → v {
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : SceneNode n ( vec_at [SceneNode] . sc nodes k )
        ( string_push_str o `node` ) ( int o k ) ( int o . n parent ) ( int o . n mesh ) ( int o . n skin ) ( int o . n camera ) ( int o . n light )
        : Aff m ( node_local n )
        ( num3 o . m x ) ( num3 o . m y ) ( num3 o . m z ) ( num3 o . m t )
        ( string_push_str o ` ` ) ( string_push_str o ( string_data . n name ) )
        ( line o )
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [Mesh] . sc meshes ) {
        : Mesh m ( vec_at [Mesh] . sc meshes k )
        ~ p . m parts {
            ( string_push_str o `part` ) ( int o k ) ( int o ( part_vertices p ) ) ( int o ( part_triangles p ) ) ( int o . p material )
            ( int o ( vec_len [f32] . p nrm ) ) ( int o ( vec_len [f32] . p uv ) ) ( int o ( vec_len [f32] . p uv1 ) ) ( int o ( vec_len [f32] . p col ) ) ( int o ( vec_len [f32] . p tan ) )
            ( int o ( vec_len [f32] . p weights ) ) ( int o ( vec_len [Morph] . p morphs ) )
            : Box3 b ( part_box p )
            ( num3 o . b lo ) ( num3 o . b hi )
            ( line o )
        }
        = k + k 1
    }
    ~ m . sc materials {
        ( string_push_str o `material` ) ( num3 o . m base ) ( num o . m alpha ) ( num o . m metallic ) ( num o . m rough ) ( num3 o . m emit ) ( num o . m ior ) ( num o . m spec ) ( num o . m transmit ) ( num o . m coat )
        ( tex o sc `base` . m base_tex ) ( tex o sc `mr` . m mr_tex ) ( tex o sc `nrm` . m nrm_tex ) ( tex o sc `emit` . m emit_tex ) ( tex o sc `occ` . m occ_tex )
        ( string_push_str o ` ` ) ( string_push_str o ( string_data . m name ) )
        ( line o )
    }
    ~ c . sc cameras { ( string_push_str o `camera` ) ( num o . c yfov ) ( num o . c aspect ) ( num o . c near ) ( num o . c far ) ( num o . c half_height ) ( line o ) }
    ~ l . sc lights { ( string_push_str o `light` ) ( int o # i . l kind ) ( num3 o . l color ) ( num o . l power ) ( num o . l inner ) ( num o . l outer ) ( line o ) }
    ~ s . sc scatters { ( string_push_str o `scatter` ) ( int o . s mesh ) ( int o . s parent ) ( int o ( scatter_len s ) ) ( line o ) }
    ~ a . sc anims {
        ( string_push_str o `anim` ) ( num o ( anim_length a ) ) ( int o ( vec_len [Motion] . a motions ) )
        : ~ i keys 0
        ~ m . a motions { = keys + keys ( vec_len [f] . m times ) }
        ( int o keys ) ( string_push_str o ` ` ) ( string_push_str o ( string_data . a name ) )
        ( line o )
    }
}

@ show String o Part p Aff w s what i k b nrm → v {
    ( string_push_str o what ) ( int o k ) ( int o ( part_triangles p ) )
    ( line o )
    : b cloud == 0 ( vec_len [u32] . p idx )
    : i n ? cloud ( part_vertices p ) ( vec_len [u32] . p idx )
    : ~ i j 0
    ~ < j n {
        : i v ? cloud j # i ( vec_at [u32] . p idx j )
        ( num3 o ( aff_point w ( at3 . p pos v ) ) )
        ? & nrm > ( vec_len [f32] . p nrm ) 0 { ( num3 o ( aff_normal w ( at3 . p nrm v ) ) ) } {}
        ? & nrm > ( vec_len [f32] . p uv ) 0 { ( num o # f ( vec_at [f32] . p uv * 2 v ) ) ( num o # f ( vec_at [f32] . p uv + * 2 v 1 ) ) } {}
        ( line o )
        = j + j 1
    }
}

@ points Scene sc f t i anim b nrm → v {
    : ~ String o ( string_new )
    : Pose p ( pose_at sc anim t )
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : SceneNode n ( vec_at [SceneNode] . sc nodes k )
        ? & >= . n mesh 0 ! ( vec_at [b] . p hidden k ) {
            : Mesh m ( vec_at [Mesh] . sc meshes . n mesh )
            : ~ i j 0
            ~ < j ( vec_len [Part] . m parts ) {
                ( show o ( pose_part sc p k j ) ? >= . n skin 0 ( aff_one ) ( vec_at [Aff] . p world k ) `# node` k nrm )
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ~ s . sc scatters {
        : i many ? ? < . s parent 0 F ( vec_at [b] . p hidden . s parent ) 0 ( scatter_len s )
        : ~ i j 0
        ~ < j many {
            : Aff w ? < . s parent 0 ( scatter_at s j ) ( aff_mul ( vec_at [Aff] . p world . s parent ) ( scatter_at s j ) )
            ~ q . ( vec_at [Mesh] . sc meshes . s mesh ) parts { ( show o q w `# scatter` j nrm ) }
            = j + j 1
        }
    }
}

@ worlds Scene sc f t i anim → v {
    : ~ String o ( string_new )
    : Pose p ( pose_at sc anim t )
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : Aff m ( vec_at [Aff] . p world k )
        ( string_push_str o `world` ) ( int o k )
        ( num3 o . m x ) ( num3 o . m y ) ( num3 o . m z ) ( num3 o . m t )
        ( string_push_str o ` ` ) ( string_push_str o ( string_data . ( vec_at [SceneNode] . sc nodes k ) name ) )
        ( line o )
        = k + k 1
    }
}

// Every file by the name a model gives it, also outside the model's folder,
// where the samples this is run on keep some of theirs.
@ around_all String dir → Around {
    ^ @ Around { \ s name → ?( Vec u ) {
            : ~ String p ( string_clone dir )
            ( string_push_char p 47 )
            ( string_push_str p name )
            ^ ?? ( read_file_bytes ( string_data p ) ) { T b → @ ?( Vec u ) { T b } F _ → @ ?( Vec u ) { F } }
        } }
}

@ main → i {
    : String path ( string_adopt ( nurl_argv_get 1 ) )
    : String how ( string_adopt ( nurl_argv_get 2 ) )
    : ~ ( Vec u ) bytes ( vec_new [u] )
    ?? ( read_file_bytes ( string_data path ) ) {
        T b → { = bytes b }
        F _ → { ( nurl_eprint `cannot read ` ) ( nurl_eprintln ( string_data path ) ) ^ 2 }
    }
    : String dir ( path_dirname ( string_data path ) )
    : ( Slice u ) b ( slice_from_vec [u] bytes )
    : Around beside ( around_all dir )
    : b fbx | ( string_ends_with path `.fbx` ) ( string_ends_with path `.FBX` )
    ?? ? fbx ( fbx_read b beside ) ( usd_read_steps b beside ( nurl_str_to_int ( nurl_argv_get 5 ) ) ) {
        F why → { ( nurl_println ( string_data why ) ) ^ 1 }
        T sc → {
            : String bad ( scene_problem sc )
            ? > ( string_len bad ) 0 { ( nurl_print `problem: ` ) ( nurl_println ( string_data bad ) ) ^ 2 } {}
            ? == 0 ( string_len how ) { ( lists sc ) ^ 0 } {}
            : f t # f ( nurl_str_to_float ( nurl_argv_get 3 ) )
            : i a ( nurl_str_to_int ( nurl_argv_get 4 ) )
            ? ( string_starts_with how `world` ) { ( worlds sc t a ) } { ( points sc t a ( string_starts_with how `pointsn` ) ) }
        }
    }
    ^ 0
}
