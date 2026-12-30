// pathtrace/render.nu — a scene drawn.
//
//   : GpuKit kit ( gk_open_best )
//   : ~ Render r ?? ( render_new kit sc 1920 1080 ) { T v → v F why → { … ^ 1 } }
//   ( render_add r sc ( pose_at sc -1 0.0 ) cam 64 )     64 paths a pixel
//   : Image im ( film_image r ( look_new ) )
//
// A film is begun with `render_begin`; every `render_add` puts more paths into it,
// each with a pose and a camera of its own, so moments spread over the time the
// shutter is open make motion blur.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/sysinfo.nu`
$ `deps/gpukit/src/checked.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `bake.nu`
$ `sky.nu`
$ `ground.nu`
$ `things.nu`
$ `kernel.nu`

// A table on the device that grows.
: Tab { GkBuf buf i n }

@ __tab_new GpuKit kit → Tab { ^ @ Tab { ( gk_buf_none GK_F32 ) 0 } }

// Room for n numbers, the first `keep` of them as they were.
@ __tab_room GpuKit kit inout Tab t i n i keep → b {
    ? & ( gk_buf_ok . t buf ) >= . t n n { ^ T } {}
    : i cap * 4 / + + n / n 4 1027 4
    : GkBuf b ( gk_dbuf_new kit cap GK_F32 )
    ? ( gk_buf_ok b ) {} { ^ F }
    ? > keep 0 { ? ( gk_dbuf_copy kit ( gk_buf_view b 0 keep ) ( gk_buf_view . t buf 0 keep ) ) {} { ^ F } } {}
    = . t buf b
    = . t n cap
    ^ T
}

@ __tab_put GpuKit kit inout Tab t i at ( Vec f32 ) v → b {
    : i n ( vec_len [f32] v )
    ? == n 0 { ^ T } {}
    ? ( __tab_room kit t + at n at ) {} { ^ F }
    ^ ( gk_dbuf_upload_bytes kit ( gk_buf_view . t buf at n ) ( gpu_bytes_f32 ( slice_from_vec [f32] v ) ) )
}

: Render {
    GpuKit kit
    i width
    i height
    i threads
    Needs needs
    // made once
    ( Vec Built ) built  // for every mesh
    ( Vec b ) bends  // the mesh is drawn bent somewhere: made again each time
    i nodes0  // numbers of nodes, triangles and their attributes that stay
    i tris0
    i inst0
    i top_still  // the tree of what is scattered, -1 none
    // on the device
    Tab nodes
    Tab tris
    Tab attr
    Tab inst
    Tab mats
    Tab tdesc
    GkBBuf texels
    Tab lights
    Tab par
    Tab share
    GkBuf film
    SkyMap sky
    Tab gh
    Tab gp
    GkBBuf gk
    Tab vd
    Tab vp
    Tab sp
    ( Vec i ) starts  // of each volume's numbers in vd
    ( Vec i ) sizes  // four numbers each: its places three ways, those of its heat
    i nvol
    f lean  // the strongest wind the trees of what is scattered leave room for, in 10 m/s
    // this film
    ( Vec f32 ) eye_words  // the last camera's frame and place, 16 numbers
    i samples
    i films  // begun so far: each has noise of its own
    i max_depth
    f clamp
}

@ __bad s why → !Render String { ^ @ !Render String { F ( string_from why ) } }

@ __bends Scene sc i mesh → b {
    ~ n . sc nodes {
        ? == . n mesh mesh {
            ? >= . n skin 0 { ^ T } {}
            ? > ( node_targets sc n ) 0 { ^ T } {}
        } {}
    }
    ^ F
}

@ __has_holes Scene sc → b {
    ~ m . sc materials {
        ? ?? . m mode { Opaque → F _ → T } { ^ T } {}
        ? & . m thin > . m transmit 0.0 { ^ T } {}
    }
    ^ F
}

// Everything about the scene that does not move goes to the device.
@ render_new GpuKit kit Scene sc i width i height → !Render String {
    ? | | < width 1 < height 1 > * width height 268435456 { ^ ( __bad `a picture of that size cannot be drawn` ) } {}
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ @ !Render String { F wrong } } {}
    : i threads ( sys_cpu_count )
    : ~ Geo g ( geo_new )
    : ( Vec Built ) built ( vec_new [Built] )
    : ( Vec b ) bends ( vec_new [b] )
    : ~ i k 0
    ~ < k ( vec_len [Mesh] . sc meshes ) {
        : b bend ( __bends sc k )
        ( vec_push [b] bends bend )
        : ( Vec Part ) none ( vec_new [Part] )
        // (a mesh that bends is kept as it stands too, when it is scattered)
        ( vec_push [Built] built ( geo_add g . ( vec_at [Mesh] . sc meshes k ) parts . sc materials threads ) )
        = k + k 1
    }
    : i nmat ( vec_len [Material] . sc materials )
    : ( Vec Part ) ball ( vec_new [Part] )
    ( vec_push [Part] ball ( splat_ball + nmat 1 ) )
    : b dots > ( vec_len [Splats] . sc splats ) 0
    : Built dot ? dots ( geo_add g ball . sc materials 1 ) @ Built { 0 0 0 ( box3_none ) ( vec_new [f32] ) }
    : ~ Render r @ Render {
        ( GpuKit_share kit ) width height threads @ Needs { F | ( __has_holes sc ) > ( vec_len [Splats] . sc splats ) 0 F F F F > ( vec_len [Splats] . sc splats ) 0 F F }
        built bends ( vec_len [f32] . g nodes ) ( vec_len [f32] . g tri ) 0 -1
        ( __tab_new kit ) ( __tab_new kit ) ( __tab_new kit ) ( __tab_new kit ) ( __tab_new kit ) ( __tab_new kit )
        ( gk_bbuf_none ) ( __tab_new kit ) ( __tab_new kit ) ( __tab_new kit ) ( gk_dbuf_new kit * 16 * width height GK_F32 )
        ( sky_map_new kit ) ( __tab_new kit ) ( __tab_new kit ) ( gk_bbuf_none ) ( __tab_new kit ) ( __tab_new kit ) ( __tab_new kit ) ( vec_new [i] ) ( vec_new [i] ) 0 0.0 ( vec_zeroed [f32] 16 ) 0 0 8 24.0
    }
    // what is scattered stands still, but for the wind: half as much again as blows now
    : V2 wd . . sc sky wind
    = . r lean * 0.15 ( float_sqrt + * . wd x . wd x * . wd y . wd y )
    : ~ Stand st ( stand_new )
    : Pose p0 ( pose_at sc -1 0.0 )
    ~ s . sc scatters {
        ? & & >= . s mesh 0 < . s mesh ( vec_len [Built] . r built ) ! . s moves {
            : i n ( scatter_len s )
            : i id ( vec_len [f32] . st rec )
            : Aff w ?? ( vec_get [Aff] . p0 world . s parent ) { T m → m F → ( aff_one ) }
            : b plain < . s parent 0
            = k 0
            ~ < k n {
                : Aff m ( scatter_at s k )
                : Aff at ? plain m ( aff_mul w m )
                // (its box may sway 0.5 + 0.3 + 0.14 + 0.06 of the wind along it, and 0.16 across)
                : f root ? < k ( vec_len [f32] . s root ) # f ( vec_at [f32] . s root k ) . . at t y
                ( stand_leaning st ( vec_at [Built] . r built . s mesh ) at + id k -1 . s give root * 1.02 . r lean )
                ? > . s give 0.0 { = . . r needs wind > . r lean 0.0 } {}
                = k + k 1
            }
        } {}
    }
    ? dots { ( __place_splats sc p0 dot st ) } {}
    ? > ( vec_len [f32] . st rec ) 0 {
        : Top t ( stand_tree st 0 threads )
        = . r top_still / ( vec_len [f32] . g nodes ) 20
        ( vec_extend [f32] . g nodes . t nodes )
        = . r nodes0 ( vec_len [f32] . g nodes )
        = . r inst0 ( vec_len [f32] . t rec )
        ? ( __tab_put kit . r inst 0 . t rec ) {} { ^ ( __bad `the device has no room for the scene` ) }
        = . . r needs two_trees T
    } {}
    : Texels tx ( bake_textures . sc textures )
    = . r texels ( gk_bbuf_new kit * 16 / + ( vec_len [u] . tx px ) 15 16 )
    ~ != 0 % ( vec_len [u] . tx px ) 16 { ( vec_push [u] . tx px # u 0 ) }
    // (water is one more material behind the scene's own)
    : ( Vec Material ) all ( mem_dup . sc materials )
    : ~ Material sea ( material_glass `water` ( v3_all 1.0 ) 0.02 )
    = . sea ior 1.333
    ?? ( vec_get [Ground] . sc grounds 0 ) { T g0 → { = . sea absorb . . g0 wet absorb } F → {} }
    ( vec_push [Material] all sea )
    ( vec_push [Material] all ( material_new `splat` ( v3_all 1.0 ) 0.0 1.0 ) )
    : ( Vec f32 ) mats ( bake_materials all )
    ( vec_put [f32] mats + * MAT_WORDS + nmat 2 23 ( bits_to_f32 | MF_SPLAT MF_UNLIT ) )
    : ( Vec f32 ) share ( bake_share )
    ( bake_glass all mats share )
    : ~ Fields fd ( fields_none )
    ?? ( vec_get [Ground] . sc grounds 0 ) { T g0 → { = fd ( bake_ground g0 ) = . . r needs land T } F → {} }
    ( vec_put [f32] . fd par 9 ( bits_to_f32 + nmat 1 ) )
    = . r gk ( gk_bbuf_new kit ( vec_len [u] . fd kinds ) )
    ? & & ( __tab_put kit . r sp 0 ( bake_splats . sc splats ) ) ( __tab_room kit . r vd 4 0 ) ( __tab_room kit . r vp 32 0 ) {} { ^ ( __bad `the device has no room for the scene` ) }
    : b ok & & & & & & & & & & ( gk_bbuf_ok . r gk ) ( gk_bbuf_upload_bytes kit . r gk ( slice_from_vec [u] . fd kinds ) ) ( __tab_put kit . r gh 0 . fd h ) ( __tab_put kit . r gp 0 . fd par ) ( gk_buf_ok . r film ) ( gk_bbuf_ok . r texels )
    ( gk_bbuf_upload_bytes kit . r texels ( slice_from_vec [u] . tx px ) )
    ( __tab_put kit . r nodes 0 . g nodes ) ( __tab_put kit . r tris 0 . g tri ) ( __tab_put kit . r attr 0 . g attr )
    & & ( __tab_put kit . r share 0 share ) ( __tab_put kit . r mats 0 mats ) ( __tab_put kit . r tdesc 0 . tx desc )
    ? ok {} { ^ ( __bad `the device has no room for the scene` ) }
    ? ( render_begin r ) {} { ^ ( __bad `the device failed` ) }
    ^ @ !Render String { T r }
}

// Every splat of the scene as an instance of one ball; its number is its place in
// what bake_splats made.
@ __place_splats Scene sc Pose p Built dot inout Stand st → v {
    : ~ i first 0
    : ~ i j 0
    ~ < j ( vec_len [Splats] . sc splats ) {
        : Splats s ( vec_at [Splats] . sc splats j )
        : i n ( splats_count s )
        : ~ i k 0
        ~ < k ( vec_len [SceneNode] . sc nodes ) {
            ? & == . ( vec_at [SceneNode] . sc nodes k ) splats j ! ( vec_at [b] . p hidden k ) {
                : Aff w ( vec_at [Aff] . p world k )
                : ~ i q 0
                ~ < q n { ( stand_add st dot ( aff_mul w ( splat_place s q ) ) + first q -1 ) = q + q 1 }
            } {}
            = k + k 1
        }
        = first + first n
        = j + j 1
    }
}

// The numbers of the scene's volumes to the device: once a film, for a simulation gives
// new ones, and again where a volume is another size than it was.
@ __put_volumes inout Render r Scene sc → b {
    ? & > ( vec_len [i] . r starts ) 0 ( __volumes_same r sc ) { ^ T } {}
    ( vec_clear [i] . r starts )
    ( vec_clear [i] . r sizes )
    : ~ i total 0
    ~ v . sc volumes { ( vec_push [i] . r sizes . v nx ) ( vec_push [i] . r sizes . v ny ) ( vec_push [i] . r sizes . v nz ) ( vec_push [i] . r sizes ( vec_len [f32] . v heat ) ) ( vec_push [i] . r starts total ) = total + total + ( vec_len [f32] . v density ) ( vec_len [f32] . v heat ) }
    ? ( __tab_room . r kit . r vd + total 4 0 ) {} { ^ F }
    : ~ i k 0
    ~ < k ( vec_len [Volume] . sc volumes ) {
        : Volume v ( vec_at [Volume] . sc volumes k )
        : i at ( vec_at [i] . r starts k )
        // (a volume whose lists do not fit its box is not drawn)
        : i n * * . v nx . v ny . v nz
        ? & == ( vec_len [f32] . v density ) n | == ( vec_len [f32] . v heat ) n == ( vec_len [f32] . v heat ) 0 {
            ? & ( __tab_put . r kit . r vd at . v density ) ( __tab_put . r kit . r vd + at n . v heat ) {} { ^ F }
        } { ( vec_put [i] . r starts k -1 ) }
        = k + k 1
    }
    ^ T
}

// An empty film.
@ render_begin inout Render r → b {
    = . r samples 0
    = . r films + . r films 1
    ( vec_clear [i] . r starts )
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev c `film` . r film )
    ^ ( gk_run_checked_dev . r kit c `film_clear` `ST(film, gid, 0.0f);` / + * 16 * . r width . r height 255 256 256 )
}

// Is the eye under the water?
@ __drowned Ground g V3 eye → b {
    ? != ( vec_len [f32] . g water ) * . g nx . g nz { ^ F } {}
    : f u / - . eye x . g x0 . g cell
    : f v / - . eye z . g z0 . g cell
    ? & & & >= u 0.0 >= v 0.0 < u # f - . g nx 1 < v # f - . g nz 1 {} { ^ F }
    : i k + * # i v . g nx # i u
    : f w # f ( vec_at [f32] . g water k )
    ^ & < . eye y w < # f ( vec_at [f32] . g height k ) w
}

@ __camera_words Render r Camera cam Aff at SkyMap sky Sky s Lights l b drowned → ( Vec f32 ) {
    : ( Vec f32 ) v ( vec_with_cap [f32] 32 )
    : f aspect ? > . cam aspect 0.0 . cam aspect / # f . r width # f . r height
    : b flat > . cam half_height 0.0
    : f hh ? flat . cam half_height ( float_tan * 0.5 . cam yfov )
    ( put3w v ( v3_unit_or . at x ( v3 1.0 0.0 0.0 ) ) * hh aspect )
    ( put3w v ( v3_unit_or . at y ( v3 0.0 1.0 0.0 ) ) hh )
    ( put3w v ( v3_unit_or . at z ( v3 0.0 0.0 1.0 ) ) ? flat 1.0 0.0 )
    ( put3w v . at t . cam lens )
    ( put4 v ( f_max 1.0e-4 . cam focus ) # f . cam blades # f . sky w # f . sky h )
    // (one less the cosine of its radius, which a cosine in 32 bits would not hold)
    : f half ( float_sin * 0.5 . l sun_size )
    : f cap ( f_max 1.0e-9 * 2.0 * half half )
    : f solid * 6.283185307179586 cap
    ( put3w v . l sun_dir cap )
    ( put3w v ( v3_scale . l sun_power / 1.0 solid ) ? > . sky sum 0.0 1.0 0.0 )
    // (what lights water from above, all round)
    ( vec_push [f32] v # f32 . r clamp )
    ( push3 v ( v3_scale ( v3_add ( v3_scale . l sun_power ( f_max 0.0 . . l sun_dir y ) ) ( v3_scale . sky up 3.141592653589793 ) ) 0.0795774715 ) )
    : Mist mi . s mist
    ( put4 v . mi density . mi base ( f_max 0.1 . mi depth ) ? drowned 1.0 0.0 )
    ( put3w v . mi color . mi forward )
    : b air & . s physical > . s haze 0.0
    ( put3w v ? air ( v3_add ( v3 0.0000058 0.0000136 0.0000331 ) ( v3_all * 0.0000044 . s haze ) ) ( v3_zero ) 0.0 )
    ( put4 v ? . s physical . s stars 0.0 . s aurora . s aurora_time 0.0 )
    : f blows * 0.1 ( float_sqrt + * . . s wind x . . s wind x * . . s wind y . . s wind y )
    : f held ? > blows . r lean / . r lean blows 1.0
    ( put4 v * * 0.1 . . s wind x held * * 0.1 . . s wind y held . s wind_time 0.0 )
    ^ v
}

@ __volumes_same Render r Scene sc → b {
    ? != ( vec_len [i] . r sizes ) * 4 ( vec_len [Volume] . sc volumes ) { ^ F } {}
    : ~ i k 0
    ~ v . sc volumes {
        ? | | | != ( vec_at [i] . r sizes k ) . v nx != ( vec_at [i] . r sizes + k 1 ) . v ny != ( vec_at [i] . r sizes + k 2 ) . v nz != ( vec_at [i] . r sizes + k 3 ) ( vec_len [f32] . v heat ) { ^ F } {}
        = k + k 4
    }
    ^ T
}

// Does it stand somewhere 32 bits can say?
@ __placed Aff m → b {
    : f most ( f_max ( f_max ( v3_len . m x ) ( v3_len . m y ) ) ( f_max ( v3_len . m z ) ( v3_len . m t ) ) )
    ^ & < most 1.0e18 ( v3_is_finite ( v3_add ( v3_add . m x . m y ) ( v3_add . m z . m t ) ) )
}

// `spp` more paths a pixel into the film, of the scene as `pose` has it, seen by
// the camera of node `cam`. F on a device error, or where a node shows a mesh that the
// scene did not have when `render_new` read it.
@ render_add inout Render r Scene sc Pose pose i cam i spp → b {
    : GpuKit kit . r kit
    : ~ Camera cm ( camera_new `` 0.8 )
    : ~ Aff cat ( aff_look ( v3 0.0 1.0 5.0 ) ( v3_zero ) ( v3 0.0 1.0 0.0 ) )
    ?? ( vec_get [SceneNode] . sc nodes cam ) {
        T n → {
            ? < cam ( vec_len [Aff] . pose world ) { = cat ( vec_at [Aff] . pose world cam ) } {}
            ?? ( vec_get [Camera] . sc cameras . n camera ) { T c → { = cm ( mem_dup c ) } F → {} }
        }
        F → {}
    }
    ? ( sky_map_ready kit . r sky . sc sky . cat t ) {} { ^ F }
    = . . r needs clouds . . r sky clouds
    // (by day the stars are there, and nobody sees them)
    = . . r needs night & . . sc sky physical & > + . . sc sky stars . . sc sky aurora 0.0 < . . . sc sky sun y -0.03
    = . . r needs air | > . . . sc sky mist density 0.0 & . . sc sky physical > . . sc sky haze 0.0
    ?? ( vec_get [Ground] . sc grounds 0 ) { T g0 → { ? ( __tab_put kit . r gp 16 ( water_words . g0 wet ) ) {} { ^ F } } F → {} }
    : ~ Lights l ( lights_new )
    = . l sun_dir . . r sky sun_dir
    = . l sun_power . . r sky sun_power
    = . l sun_size . . r sky sun_size
    : ~ Stand st ( stand_new )
    : ~ Geo bent ( geo_new )
    : ~ i k 0
    ~ < k ( vec_len [SceneNode] . sc nodes ) {
        : SceneNode n ( vec_at [SceneNode] . sc nodes k )
        // (a mesh render_new has not read)
        ? >= . n mesh ( vec_len [Built] . r built ) { ^ F } {}
        : ~ b gone T
        ? < k ( vec_len [b] . pose hidden ) { = gone | ( vec_at [b] . pose hidden k ) ! ( __placed ( vec_at [Aff] . pose world k ) ) } {}
        ? gone {} {
            : Aff m ( vec_at [Aff] . pose world k )
            ? >= . n light 0 { ( lights_add l ( vec_at [Light] . sc lights . n light ) m ) } {}
            ? >= . n mesh 0 {
                ? ( vec_at [b] . r bends . n mesh ) {
                    : ( Vec Part ) parts ( vec_new [Part] )
                    : ~ i j 0
                    ~ < j ( vec_len [Part] . ( vec_at [Mesh] . sc meshes . n mesh ) parts ) { ( vec_push [Part] parts ( pose_part sc pose k j ) ) = j + j 1 }
                    : ~ Built b ( geo_add bent parts . sc materials . r threads )
                    = . b node0 + . b node0 / . r nodes0 20
                    = . b tri0 + . b tri0 / . r tris0 12
                    : Aff at ? >= . n skin 0 ( aff_one ) m
                    ( stand_add st b at k ( lights_add_shine l . b shine at . sc materials ) )
                } {
                    : Built b ( vec_at [Built] . r built . n mesh )
                    ( stand_add st b m k ( lights_add_shine l . b shine m . sc materials ) )
                }
            } {}
        }
        = k + k 1
    }
    ~ s . sc scatters {
        ? & & . s moves >= . s mesh 0 < . s mesh ( vec_len [Built] . r built ) {
            : i n ( scatter_len s )
            : Aff w ?? ( vec_get [Aff] . pose world . s parent ) { T m → m F → ( aff_one ) }
            = k 0
            ~ < k n { ( stand_add st ( vec_at [Built] . r built . s mesh ) ( aff_mul w ( scatter_at s k ) ) k -1 ) = k + k 1 }
        } {}
    }
    ? ( __put_volumes r sc ) {} { ^ F }
    : ( Vec f32 ) boxes ( bake_volumes sc pose . r starts l )
    = . r nvol / ( vec_len [f32] boxes ) VOL_WORDS
    = . . r needs smoke > . r nvol 0
    ? ( __tab_put kit . r vp 0 boxes ) {} { ^ F }
    ( lights_finish l )
    : Top t ( stand_tree st / . r inst0 16 . r threads )
    : i top / + . r nodes0 ( vec_len [f32] . bent nodes ) 20
    ( vec_extend [f32] . bent nodes . t nodes )
    ? == ( vec_len [f32] . t rec ) 0 { ( vec_extend [f32] . t rec ( vec_zeroed [f32] 16 ) ) } {}
    : b ok & & & & & ( __tab_put kit . r nodes . r nodes0 . bent nodes )
    ( __tab_put kit . r tris . r tris0 . bent tri ) ( __tab_put kit . r attr * / . r tris0 12 16 . bent attr )
    ( __tab_put kit . r inst . r inst0 . t rec ) ( __tab_put kit . r lights 0 . l rec )
    & ( __tab_room kit . r tris 12 0 ) ( __tab_room kit . r attr 16 0 )
    ? ok {} { ^ F }
    : ( Vec f32 ) words ( __camera_words r cm cat . r sky . sc sky l ?? ( vec_get [Ground] . sc grounds 0 ) { T g → ( __drowned g . cat t ) F → F } )
    = k 0
    ~ < k 16 { ( vec_put [f32] . r eye_words k ( vec_at [f32] words k ) ) = k + k 1 }
    ? ( __tab_put kit . r par 0 words ) {} { ^ F }
    : ~ GkCall c ( gk_call_new )
    ( gk_call_dev_in c `bvh_n` . . r nodes buf ) ( gk_call_dev_in c `bvh_t` . . r tris buf ) ( gk_call_dev_in c `bvh_i` . . r inst buf )
    ( gk_call_dev_in c `attr` . . r attr buf ) ( gk_call_dev_in c `mats` . . r mats buf ) ( gk_call_dev_in c `tdesc` . . r tdesc buf )
    ( gk_call_bytes_in c `texels` . r texels )
    ( gk_call_dev_in c `lights` . . r lights buf ) ( gk_call_dev_in c `par` . . r par buf ) ( gk_call_dev_in c `share` . . r share buf )
    ( gk_call_dev_in c `sky` . . r sky whole ) ( gk_call_dev_in c `clear` . . r sky clear ) ( gk_call_bytes_in c `cn` . . r sky noise ) ( gk_call_dev_in c `cw` . . r sky weather ) ( gk_call_dev_in c `cs` . . r sky shade ) ( gk_call_dev_in c `cp` . . r sky cp )
    ( gk_call_dev_in c `vd` . . r vd buf ) ( gk_call_dev_in c `vp` . . r vp buf ) ( gk_call_dev_in c `sp` . . r sp buf ) ( gk_call_i64 c `nvol` . r nvol )
    ( gk_call_dev_in c `gh` . . r gh buf ) ( gk_call_dev_in c `gp` . . r gp buf ) ( gk_call_bytes_in c `gk` . r gk ) ( gk_call_dev_in c `sky_keep` . . r sky keep ) ( gk_call_dev_in c `sky_other` . . r sky other )
    ( gk_call_dev c `film` . r film )
    ( gk_call_i64 c `width` . r width ) ( gk_call_i64 c `height` . r height )
    ( gk_call_i64 c `spp` spp ) ( gk_call_i64 c `sample0` . r samples ) ( gk_call_i64 c `seed` . r films )
    ( gk_call_i64 c `top` top ) ( gk_call_i64 c `top2` . r top_still ) ( gk_call_i64 c `nlights` . l n ) ( gk_call_i64 c `max_depth` . r max_depth )
    : Needs nd . r needs
    : ~ String tag ( string_from `path` )
    ( string_push_str tag ? . nd two_trees `2` `1` ) ( string_push_str tag ? . nd holes `h` `o` ) ( string_push_str tag ? . nd land `g` `o` ) ( string_push_str tag ? . nd clouds `c` `o` ) ( string_push_str tag ? . nd air `a` `o` ) ( string_push_str tag ? . nd smoke `s` `o` ) ( string_push_str tag ? . nd splats `x` `o` ) ( string_push_str tag ? . nd night `n` `o` ) ( string_push_str tag ? . nd wind `w` `o` )
    : i batch 8
    : ~ i done 0
    ~ < done spp {
        : i m ? < - spp done batch - spp done batch
        : b _a ( gk_call_set_i64 c `spp` m )
        : b _b ( gk_call_set_i64 c `sample0` . r samples )
        ? ( gk_run_checked_dev_tagged kit c `pathtrace` ( string_data tag ) \ → String { ^ ( path_kernel nd ) } * / + . r width 15 16 / + . r height 15 16 256 ) {} {
            ( nurl_eprintln ( gk_checked_error c ) )
            ^ F
        }
        = . r samples + . r samples m
        = done + done m
    }
    ^ ( gk_sync kit )
}
