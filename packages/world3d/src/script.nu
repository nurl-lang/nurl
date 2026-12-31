// world3d/script.nu — a film written down: TOML or JSON into a scene and what
// changes in it.
//
//   : Script p ?? ( script_read `film.toml` ) { T v → v F why → { … } }
//   ( script_film p `film.mp4` )
//
// Every key is known: one that is not is an error that says where it stands and what
// could stand there. Places are [x, y, z] in metres, +Y up; angles are degrees;
// colours "#rrggbb" or [r, g, b] in linear light.
//
//   [film]        size fps seconds paths quality shutter depth
//   [look]        exposure auto contrast saturation warmth bloom vignette grain smooth
//   [sky]         color, or sun haze clouds mist stars aurora; moves
//   [world]       seed view nth autumn snow relief peaks wind wave clear
//   [materials.x] base metallic rough glass ior emit coat sheen leaf picture normals bumps
//   [[things]]    name shape | model, size detail material at turn scale of moves hidden
//                 falls stands speed spin density friction bounce on_land
//   [[lights]]    kind at to color power size angle w h
//   [camera]      from to fov lens focus blades moves on_land
//   [[fires]]     at size seed
//   [[falling]]   kind count box wind
//   [sound]       file wind leaves stream fire birds room fade notes
//
// `moves` is a list of moments: { t = 2.0, … } with the keys that change; between
// them they change smoothly.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/toml.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/image/src/image.nu`
$ `deps/model3d/src/model3d.nu`
$ `deps/audio/src/wav.nu`
$ `studio.nu`
$ `land.nu`
$ `falls.nu`
$ `living.nu`
$ `sound.nu`

// Numbers over time: `n` tracks of one number each, all empty while nothing moves.
: Moving { ( Vec Track1 ) t }

@ __moving i n → Moving {
    : ( Vec Track1 ) t ( vec_new [Track1] )
    : ~ i k 0
    ~ < k n { ( vec_push [Track1] t ( track1_new ) ) = k + k 1 }
    ^ @ Moving { t }
}

@ __moves Moving m i k → b { ^ > ( vec_len [f] . . ( vec_at [Track1] . m t k ) t t ) 0 }

@ __value Moving m i k f t f still → f { ^ ? ( __moves m k ) ( track1_at ( vec_at [Track1] . m t k ) t ) still }

@ __key Moving m i k f t f x → v {
    : ~ Track1 tr ( mem_dup ( vec_at [Track1] . m t k ) )
    ( track1_key tr t x )
    ( vec_put [Track1] . m t k tr )
}

// The camera's numbers: from, to, fov, lens, focus. The sky's: the sun's height and
// direction, haze, cover, mist, aurora.
: i CAM_TRACKS 9

: i SKY_TRACKS 6

: Script {
    Scene scene
    Shot shot
    Look look
    f seconds
    i camera  // its node
    V3 from
    V3 to
    b placed  // the script says where the camera is
    b aimed  // …and what it looks at
    Moving cam
    b sun  // the sky has one
    f height  // degrees
    f around
    V3 wind  // of the clouds, m/s
    Moving sky
    ( Vec Site ) land  // one, or none
    b rides  // the camera's heights are over the land
    f wave
    ( Vec FireAsk ) fires
    ( Vec FallingAsk ) falling
    SoundAsk sound
}

: FireAsk { V3 at f size i seed }

: FallingAsk { Falling kind i count V3 box V3 wind }

: NoteAsk { f at f long f hz f loud f pan b pad }

// How loud each is, 0 … 1; `file`: a WAV laid under it.
: SoundAsk { String file f wind f leaves f stream f fire f birds f room f fade_in f fade_out ( Vec NoteAsk ) notes }

@ __quiet → SoundAsk { ^ @ SoundAsk { ( string_new ) 0.0 0.0 0.0 0.0 0.0 0.0 0.0 0.0 ( vec_new [NoteAsk] ) } }

// What goes on by itself while a script's film runs, in the scene it runs in.
: Alive { ( Vec Hearth ) fires ( Vec Shower ) showers }

// Whoever goes to and fro in time wants a fire at once, and need not have the film's own
// flames: from here on a jump begins it three seconds earlier, not at the film's start.
@ alive_loose inout Alive a → v {
    : ( Vec Hearth ) fires ( vec_new [Hearth] )
    ~ > ( vec_len [Hearth] . a fires ) 0 { : ~ Hearth h ?? ( vec_pop [Hearth] . a fires ) { T v → v F → { ^ } } = . h loose T ( vec_insert [Hearth] fires 0 h ) }
    = . a fires fires
    : ( Vec Shower ) showers ( vec_new [Shower] )
    ~ > ( vec_len [Shower] . a showers ) 0 { : ~ Shower w ?? ( vec_pop [Shower] . a showers ) { T v → v F → { ^ } } = . w loose T ( vec_insert [Shower] showers 0 w ) }
    = . a showers showers
}

// What went wrong first, "" while nothing did; where the script's files are, and whether
// it may name those there and below alone; how long the film is.
: _Reading { String why String dir b kept f seconds }

@ __wrong inout _Reading r s where s what → v {
    ? > ( string_len . r why ) 0 { ^ } {}
    : ~ String o ( string_from where )
    ( string_push_str o `: ` )
    ( string_push_str o what )
    = . r why o
}

@ __sub s where s key → String {
    : ~ String o ( string_from where )
    ? > ( nurl_str_len where ) 0 { ( string_push_str o `.` ) } {}
    ( string_push_str o key )
    ^ o
}

@ __nth s where i k → String {
    : ~ String o ( string_from where )
    ( string_push_str o `[` ) ( string_push_int o k ) ( string_push_str o `]` )
    ^ o
}

// Every key of j is one of `known` (words with blanks between).
@ __only inout _Reading r Json j s where s known → v {
    ? ( json_is_obj j ) {} { ( __wrong r where `a table is meant to stand here` ) ^ }
    : ( Vec String ) ks ( json_obj_keys j )
    : ( Vec ( Slice u ) ) words ( bytes_split ( slice_of_str known ) 32 )
    ~ k ks {
        : ~ b found F
        ~ w words { ? ( slice_bytes_eq w ( slice_of_str ( string_data k ) ) ) { = found T } {} }
        ? found {} {
            : ~ String o ( string_from `there is no '` )
            ( string_push_str o ( string_data k ) )
            ( string_push_str o `' here; there is: ` )
            ( string_push_str o known )
            ( __wrong r where ( string_data o ) )
        }
    }
}

// Ten thousand kilometres, a hundred days: no film needs more, and a square of it is
// still a number.
@ __sane f x → b { ^ <= ( float_abs x ) 1.0e7 }

// A whole number that may be large: a seed.
@ __seed inout _Reading r Json j s where i other → i {
    ^ ?? ( json_obj_get j `seed` ) {
        T v → ?? ( json_num_as_f v ) {
            T x → ? <= ( float_abs x ) 9.0e15 # i x { ( __wrong r ( string_data ( __sub where `seed` ) ) `this number is too large` ) other }
            F → { ( __wrong r ( string_data ( __sub where `seed` ) ) `a number is meant to stand here` ) other }
        }
        F → other
    }
}

@ __num inout _Reading r Json j s where s key f other → f {
    ^ ?? ( json_obj_get j key ) {
        T v → ?? ( json_num_as_f v ) {
            T x → ? ( __sane x ) x { ( __wrong r ( string_data ( __sub where key ) ) `this number is too large` ) other }
            F → { ( __wrong r ( string_data ( __sub where key ) ) `a number is meant to stand here` ) other }
        }
        F → other
    }
}

@ __flag inout _Reading r Json j s where s key b other → b {
    ^ ?? ( json_obj_get j key ) {
        T v → { ? ( json_is_bool v ) {} { ( __wrong r ( string_data ( __sub where key ) ) `true or false is meant to stand here` ) } ( json_as_bool v ) }
        F → other
    }
}

@ __text inout _Reading r Json j s where s key s other → String {
    ^ ?? ( json_obj_get j key ) {
        T v → { ? ( json_is_str v ) {} { ( __wrong r ( string_data ( __sub where key ) ) `a text is meant to stand here` ) } ( string_from ( json_as_str v ) ) }
        F → ( string_from other )
    }
}

@ __nums inout _Reading r Json v s where i n → ( Vec f ) {
    : ( Vec f ) out ( vec_new [f] )
    ? & ( json_is_arr v ) == ( json_arr_len v ) n {
        : ~ i k 0
        ~ < k n { ( vec_push [f] out ?? ( json_arr_get v k ) { T x → ?? ( json_num_as_f x ) { T y → ? ( __sane y ) y { ( __wrong r where `one of these numbers is too large` ) 0.0 } F → { ( __wrong r where `these are meant to be numbers` ) 0.0 } } F → 0.0 } ) = k + k 1 }
    } {
        : ~ String o ( string_from `a list of ` )
        ( string_push_int o n ) ( string_push_str o ` numbers is meant to stand here` )
        ( __wrong r where ( string_data o ) )
        ~ < ( vec_len [f] out ) n { ( vec_push [f] out 0.0 ) }
    }
    ^ out
}

@ __vec3 inout _Reading r Json j s where s key V3 other → V3 {
    ^ ?? ( json_obj_get j key ) {
        T v → { : ( Vec f ) x ( __nums r v ( string_data ( __sub where key ) ) 3 ) ( v3 ( vec_at [f] x 0 ) ( vec_at [f] x 1 ) ( vec_at [f] x 2 ) ) }
        F → other
    }
}

@ __hex_digit i c → i { ? & >= c 48 <= c 57 { ^ - c 48 } {} ? & >= c 97 <= c 102 { ^ - c 87 } {} ? & >= c 65 <= c 70 { ^ - c 55 } {} ^ -1 }

@ __color inout _Reading r Json j s where s key V3 other → V3 {
    ?? ( json_obj_get j key ) {
        T v → {
            : String w ( __sub where key )
            ? ( json_is_str v ) {
                : ( Slice u ) t ( slice_of_str ( json_as_str v ) )
                : ~ i c 0
                : ~ b good & == ( slice_len [u] t ) 7 == ( slice_byte t 0 ) 35
                : ~ i k 1
                ~ & good < k 7 { : i d ( __hex_digit ( slice_byte t k ) ) ? < d 0 { = good F } { = c + * c 16 d } = k + k 1 }
                ? good { ^ ( rgb_hex c ) } {}
                ( __wrong r ( string_data w ) `a colour is "#rrggbb" or [r, g, b]` )
                ^ other
            } {}
            : ( Vec f ) x ( __nums r v ( string_data w ) 3 )
            ^ ( v3 ( vec_at [f] x 0 ) ( vec_at [f] x 1 ) ( vec_at [f] x 2 ) )
        }
        F → { ^ other }
    }
}

@ __rad f deg → f { ^ * deg 0.017453292519943295 }

// Degrees about x, then y, then z (as a hand turns a thing: first nod, then turn).
@ __turned V3 d → Quat {
    ^ ( quat_mul ( quat_axis ( v3 0.0 1.0 0.0 ) ( __rad . d y ) ) ( quat_mul ( quat_axis ( v3 1.0 0.0 0.0 ) ( __rad . d x ) ) ( quat_axis ( v3 0.0 0.0 1.0 ) ( __rad . d z ) ) ) )
}

// The file a script names, "" where it may not.
@ __beside inout _Reading r s where s name → String {
    : String p ( path_join ( string_data . r dir ) name )
    ? . r kept {
        ? & ( path_rel_ok name ) | ! ( file_exists ( string_data p ) ) ( path_within ( string_data . r dir ) ( string_data p ) ) {} {
            ( __wrong r where `only files in the server's own directory and below can be named here` )
            ^ ( string_new )
        }
    } {}
    ^ p
}

// ── materials ──

@ __picture_of inout _Reading r inout Scene sc Json j s where s key b srgb → TexRef {
    : String name ( __text r j where key `` )
    ? == ( string_len name ) 0 { ^ ( tex_none ) } {}
    : String w ( __sub where key )
    : String file ( __beside r ( string_data w ) ( string_data name ) )
    ? == ( string_len file ) 0 { ^ ( tex_none ) } {}
    ?? ( read_file_bytes ( string_data file ) ) {
        T bytes → {
            ?? ( image_decode bytes ) {
                T im → { ^ ( tex_ref ( scene_texture sc ( texture_new ( string_data name ) im srgb ) ) ) }
                F → { ( __wrong r ( string_data w ) ( image_error ) ) ^ ( tex_none ) }
            }
        }
        F _ → { ( __wrong r ( string_data w ) `this picture cannot be read` ) ^ ( tex_none ) }
    }
}

@ __material inout _Reading r inout Scene sc Json j s where s name → Material {
    ( __only r j where `base metallic rough glass ior thin emit coat coat_rough sheen aniso leaf two_sided picture normals tile spec` )
    : ~ Material m ( material_new name ( __color r j where `base` ( v3_all 0.8 ) ) ( __num r j where `metallic` 0.0 ) ( __num r j where `rough` 0.5 ) )
    ? ( json_obj_has j `glass` ) {
        : V3 tint ( __color r j where `glass` ( v3_all 1.0 ) )
        : ~ Material g ( material_glass name tint ( __num r j where `rough` 0.0 ) )
        = . g base ( __color r j where `base` ( v3_all 1.0 ) )
        = m g
    } {}
    = . m ior ( __num r j where `ior` 1.5 )
    = . m thin ( __flag r j where `thin` F )
    = . m emit ( __color r j where `emit` ( v3_zero ) )
    = . m coat ( __num r j where `coat` 0.0 )
    = . m coat_rough ( __num r j where `coat_rough` 0.03 )
    = . m sheen ( __color r j where `sheen` ( v3_zero ) )
    = . m aniso ( f_clamp ( __num r j where `aniso` 0.0 ) -1.0 1.0 )
    = . m through ( f_clamp ( __num r j where `leaf` 0.0 ) 0.0 1.0 )
    = . m two_sided | ( __flag r j where `two_sided` F ) > . m through 0.0
    = . m spec ( __num r j where `spec` 1.0 )
    : f tile ( __num r j where `tile` 1.0 )
    : ~ TexRef a ( __picture_of r sc j where `picture` T )
    : ~ TexRef b ( __picture_of r sc j where `normals` F )
    = . a su tile = . a sv tile = . b su tile = . b sv tile
    = . m base_tex a
    = . m nrm_tex b
    ? >= . a tex 0 { ? ( json_obj_has j `base` ) {} { = . m base ( v3_all 1.0 ) } } {}
    ^ m
}

@ __material_named Scene sc s name → i {
    : ~ i k 0
    ~ < k ( vec_len [Material] . sc materials ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [Material] . sc materials k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// ── things ──

// `size` of a shape: one number for all ways, or three.
@ __size3 inout _Reading r Json j s where V3 other → V3 {
    ?? ( json_obj_get j `size` ) {
        T v → { ?? ( json_num_as_f v ) { T _ → { ^ ( v3_all ( __num r j where `size` 1.0 ) ) } F → { ^ ( __vec3 r j where `size` other ) } } }
        F → { ^ other }
    }
}

@ __shape inout _Reading r Json j s where s kind → Part {
    : V3 z ( __size3 r j where ( v3_all 1.0 ) )
    : i n # i ( f_clamp ( __num r j where `detail` 64.0 ) 3.0 1024.0 )
    ? != 0 ( nurl_str_eq kind `box` ) { ^ ( shape_box z ) } {}
    ? != 0 ( nurl_str_eq kind `sphere` ) { ^ ( shape_sphere * 0.5 . z x n ) } {}
    ? != 0 ( nurl_str_eq kind `plane` ) { ^ ( shape_plane . z x . z z 1 ) } {}
    ? != 0 ( nurl_str_eq kind `cylinder` ) { ^ ( shape_cylinder * 0.5 . z x . z y n ) } {}
    ? != 0 ( nurl_str_eq kind `cone` ) { ^ ( shape_cone * 0.5 . z x 0.0 . z y n ) } {}
    ? != 0 ( nurl_str_eq kind `torus` ) { ^ ( shape_torus * 0.5 . z x * 0.5 . z y n / + n 1 2 ) } {}
    ( __wrong r ( string_data ( __sub where `shape` ) ) `a shape is box, sphere, plane, cylinder, cone or torus` )
    ^ ( part_new -1 )
}

// The moves of a thing as an animation of its node.
@ __thing_moves inout _Reading r inout Scene sc Json j s where i node → v {
    ?? ( json_obj_get j `moves` ) {
        T list → {
            : String w ( __sub where `moves` )
            ? ( json_is_arr list ) {} { ( __wrong r ( string_data w ) `a list of moments is meant to stand here` ) ^ }
            : ~ Track3 at ( track3_new )
            : ~ Track3 scale ( track3_new )
            : ~ Track3 turn ( track3_new )
            : ~ i k 0
            ~ < k ( json_arr_len list ) {
                ?? ( json_arr_get list k ) {
                    T m → {
                        : String wk ( __nth ( string_data w ) k )
                        : s ws ( string_data wk )
                        ( __only r m ws `t at turn scale` )
                        : f t ( __num r m ws `t` 0.0 )
                        ? ( json_obj_has m `at` ) { ( track3_key at t ( __vec3 r m ws `at` ( v3_zero ) ) ) } {}
                        ? ( json_obj_has m `turn` ) { ( track3_key turn t ( __vec3 r m ws `turn` ( v3_zero ) ) ) } {}
                        ? ( json_obj_has m `scale` ) { ( track3_key scale t ( __vec3 r m ws `scale` ( v3_all 1.0 ) ) ) } {}
                    }
                    F → {}
                }
                = k + k 1
            }
            : ~ Anim a @ Anim { ( string_from `moves` ) ( vec_new [Motion] ) F }
            ( __baked a node at @ Moves { Place } F . r seconds )
            ( __baked a node turn @ Moves { Turn } T . r seconds )
            ( __baked a node scale @ Moves { Size } F . r seconds )
            : i _a ( scene_anim sc a )
        }
        F → {}
    }
}

// A track as keys thirty a second, as far as the film goes. Between two moments that lie
// far apart as many as its curve needs: 200, and one for every ten degrees it turns.
@ __baked inout Anim a i node Track3 t Moves what b angles f seconds → v {
    : i n ( vec_len [f] . t t )
    ? == n 0 { ^ } {}
    : ~ Motion mo @ Motion { node what @ Between { Linear } ( vec_new [f] ) ( vec_new [f] ) }
    : f end + 1.0 seconds
    : ~ f from ( vec_at [f] . t t 0 )
    ( __bake_one mo t angles from )
    : ~ i k 1
    ~ & < k n < from end {
        : f to ( vec_at [f] . t t k )
        : V3 d ( v3_sub ( vec_at [V3] . t v k ) ( vec_at [V3] . t v - k 1 ) )
        : f turns ? angles / ( f_max ( float_abs . d x ) ( f_max ( float_abs . d y ) ( float_abs . d z ) ) ) 10.0 0.0
        : f most ( f_clamp turns 200.0 100000.0 )
        : i m # i ( float_ceil ( f_clamp * 30.0 - to from 1.0 most ) )
        : ~ i q 1
        ~ <= q m { ( __bake_one mo t angles ? == q m to + from / * - to from # f q # f m ) = q + q 1 }
        = from to
        = k + k 1
    }
    ( vec_push [Motion] . a motions mo )
}

@ __bake_one inout Motion mo Track3 t b angles f x → v {
    : V3 v ( track3_at t x )
    ( vec_push [f] . mo times x )
    ? angles {
        : Quat q ( __turned v )
        ( vec_push [f] . mo values . q x ) ( vec_push [f] . mo values . q y ) ( vec_push [f] . mo values . q z ) ( vec_push [f] . mo values . q w )
    } { ( vec_push [f] . mo values . v x ) ( vec_push [f] . mo values . v y ) ( vec_push [f] . mo values . v z ) }
}

// What falls and what it falls on, while the things are read.
: _Fall { i node b falls Drop drop String where }

@ __thing inout _Reading r inout Scene sc Json j s where ( Vec Site ) land ( Vec _Fall ) falls → v {
    ( __only r j where `name shape model size detail material at turn scale of moves hidden flat falls stands speed spin density friction bounce on_land` )
    : String name ( __text r j where `name` where )
    : String shape ( __text r j where `shape` `` )
    : String mat ( __text r j where `material` `` )
    : ~ i mk -1
    ? > ( string_len mat ) 0 {
        = mk ( __material_named sc ( string_data mat ) )
        ? < mk 0 { ( __wrong r ( string_data ( __sub where `material` ) ) `there is no material of that name` ) } {}
    } {}
    : ~ i parent -1
    : String of ( __text r j where `of` `` )
    ? > ( string_len of ) 0 {
        = parent ( scene_find sc ( string_data of ) )
        ? < parent 0 { ( __wrong r ( string_data ( __sub where `of` ) ) `there is no thing of that name above` ) } {}
    } {}
    : ~ What w ( nothing )
    ? > ( string_len shape ) 0 {
        : ~ Part p ( __shape r j where ( string_data shape ) )
        ? ( __flag r j where `flat` F ) { = p ( part_flat p ) } {}
        = w ( mesh_at ( scene_mesh sc ( mesh_of_part ( string_data name ) p mk ) ) )
    } {}
    : ~ SceneNode n ( scene_node_new ( string_data name ) parent w )
    : ~ V3 at ( __vec3 r j where `at` ( v3_zero ) )
    ? ( __flag r j where `on_land` F ) { ~ p land { = at ( v3 . at x + . at y ( site_height p . at x . at z ) . at z ) } } {}
    ? < parent 0 { ~ p land { = . n parent . p hub } } {}
    = . n t at
    = . n r ( __turned ( __vec3 r j where `turn` ( v3_zero ) ) )
    = . n s ?? ( json_obj_get j `scale` ) { T v → ?? ( json_num_as_f v ) { T _ → ( v3_all ( __num r j where `scale` 1.0 ) ) F → ( __vec3 r j where `scale` ( v3_all 1.0 ) ) } F → ( v3_all 1.0 ) }
    = . n hidden ( __flag r j where `hidden` F )
    : i node ( scene_node sc n )
    ( __thing_moves r sc j where node )
    : b drops ( __flag r j where `falls` F )
    ? | drops ( __flag r j where `stands` F ) {
        ? | > ( string_len shape ) 0 ( json_obj_has j `model` ) {} { ( __wrong r where `what falls or stands has a shape or a model` ) }
        ? & drops != 0 ( nurl_str_eq ( string_data shape ) `plane` ) { ( __wrong r ( string_data ( __sub where `falls` ) ) `a plane has no body to fall with: a thin box has` ) } {}
        ? >= parent 0 { ( __wrong r where `a thing that falls or stands is on no other ("of")` ) } {}
        ? ( json_obj_has j `moves` ) { ( __wrong r where `a thing that falls or stands has no "moves"` ) } {}
        : ~ Drop d ( drop_new )
        = . d speed ( __vec3 r j where `speed` ( v3_zero ) )
        : V3 sp ( __vec3 r j where `spin` ( v3_zero ) )
        = . d spin ( v3 ( __rad . sp x ) ( __rad . sp y ) ( __rad . sp z ) )
        = . d density ( __num r j where `density` . d density )
        = . d friction ( __num r j where `friction` . d friction )
        = . d bounce ( __num r j where `bounce` . d bounce )
        ( vec_push [_Fall] falls @ _Fall { node drops d ( string_from where ) } )
    } {}
    : String model ( __text r j where `model` `` )
    ? > ( string_len model ) 0 { ( __model r sc where ( string_data model ) node mk ) } {}
}

// A model file's scene under the node: every number in it moves up by what is there.
@ __model inout _Reading r inout Scene sc s where s file i under i mk → v {
    : String path ( __beside r ( string_data ( __sub where `model` ) ) file )
    ? == ( string_len path ) 0 { ^ } {}
    ?? ( model_load ( string_data path ) ) {
        T m → {
            : i first ( vec_len [SceneNode] . sc nodes )
            : i a0 ( vec_len [Anim] . sc anims )
            : i m0 ( vec_len [Mesh] . sc meshes )
            ( scene_merge sc m under )
            // a material that the script names is that of all its parts
            : ~ i k m0
            ~ & >= mk 0 < k ( vec_len [Mesh] . sc meshes ) {
                : ( Vec Part ) parts . ( vec_at [Mesh] . sc meshes k ) parts
                : ~ i j 0
                ~ < j ( vec_len [Part] parts ) { : ~ Part q ( mem_dup ( vec_at [Part] parts j ) ) = . q material mk ( vec_put [Part] parts j q ) = j + j 1 }
                = k + k 1
            }
            // what a model does it does over and over
            = k a0
            ~ < k ( vec_len [Anim] . sc anims ) { : ~ Anim an ( mem_dup ( vec_at [Anim] . sc anims k ) ) = . an loops T ( vec_put [Anim] . sc anims k an ) = k + k 1 }
        }
        F why → { ( __wrong r ( string_data ( __sub where `model` ) ) ( string_data why ) ) }
    }
}

// ── lights, camera, sky ──

@ __light inout _Reading r inout Scene sc Json j s where ( Vec Site ) land → v {
    ( __only r j where `kind at to color power size angle w h` )
    : String kind ( __text r j where `kind` `point` )
    : s ks ( string_data kind )
    : ~ LightKind k @ LightKind { Point }
    ? != 0 ( nurl_str_eq ks `sun` ) { = k @ LightKind { Sun } } {
        ? != 0 ( nurl_str_eq ks `spot` ) { = k @ LightKind { Spot } } {
            ? != 0 ( nurl_str_eq ks `panel` ) { = k @ LightKind { Quad } } {
                ? != 0 ( nurl_str_eq ks `point` ) {} { ( __wrong r ( string_data ( __sub where `kind` ) ) `a light is point, spot, panel or sun` ) }
            }
        }
    }
    : f power ( __num r j where `power` 10.0 )
    ? < power 0.0 { ( __wrong r ( string_data ( __sub where `power` ) ) `a lamp takes no light away: 0 or more` ) } {}
    : ~ Light l ( light_new ks k ( __color r j where `color` ( v3_all 1.0 ) ) power )
    = . l size ( __num r j where `size` 0.0 )
    : f an ( __rad ( __num r j where `angle` 45.0 ) )
    = . l outer * 0.5 an
    = . l inner * 0.35 an
    = . l w ( __num r j where `w` 1.0 )
    = . l h ( __num r j where `h` 1.0 )
    : V3 at ( __vec3 r j where `at` ( v3 0.0 3.0 0.0 ) )
    : ~ SceneNode n ( scene_node_new ks -1 ( light_at ( scene_light sc l ) ) )
    = . n trs F
    = . n m ( aff_look at ( __vec3 r j where `to` ( v3_sub at ( v3 0.0 1.0 0.0 ) ) ) ( v3 0.0 1.0 0.0 ) )
    ~ p land { = . n parent . p hub }
    : i _n ( scene_node sc n )
}

@ __key3 Moving m i k f t V3 v → v { ( __key m k t . v x ) ( __key m + k 1 t . v y ) ( __key m + k 2 t . v z ) }

// Is the key there, or in one of the moves?
@ __told Json j s key → b {
    ? ( json_obj_has j key ) { ^ T } {}
    ?? ( json_obj_get j `moves` ) {
        T list → {
            : ~ i k 0
            ~ < k ( json_arr_len list ) { ?? ( json_arr_get list k ) { T m → { ? ( json_obj_has m key ) { ^ T } {} } F → {} } = k + k 1 }
        }
        F → {}
    }
    ^ F
}

@ __camera inout _Reading r inout Script p Json j → v {
    : s where `camera`
    ( __only r j where `from to fov lens focus blades moves on_land` )
    = . p rides ( __flag r j where `on_land` F )
    = . p from ( __vec3 r j where `from` . p from )
    = . p to ( __vec3 r j where `to` . p to )
    = . p placed ( __told j `from` )
    = . p aimed ( __told j `to` )
    : ~ Camera c ( camera_new `camera` ( __rad ( f_clamp ( __num r j where `fov` 40.0 ) 0.1 170.0 ) ) )
    = . c lens ( __num r j where `lens` 0.0 )
    = . c focus ( __num r j where `focus` 0.0 )
    = . c blades # i ( f_clamp ( __num r j where `blades` 0.0 ) 0.0 64.0 )
    ( vec_put [Camera] . . p scene cameras 0 c )
    ?? ( json_obj_get j `moves` ) {
        T list → {
            ? ( json_is_arr list ) {} { ( __wrong r `camera.moves` `a list of moments is meant to stand here` ) }
            : ~ i k 0
            ~ < k ( json_arr_len list ) {
                ?? ( json_arr_get list k ) {
                    T m → {
                        : String wk ( __nth `camera.moves` k )
                        : s ws ( string_data wk )
                        ( __only r m ws `t from to fov lens focus` )
                        : f t ( __num r m ws `t` 0.0 )
                        ? ( json_obj_has m `from` ) { ( __key3 . p cam 0 t ( __vec3 r m ws `from` ( v3_zero ) ) ) } {}
                        ? ( json_obj_has m `to` ) { ( __key3 . p cam 3 t ( __vec3 r m ws `to` ( v3_zero ) ) ) } {}
                        ? ( json_obj_has m `fov` ) { ( __key . p cam 6 t ( __rad ( f_clamp ( __num r m ws `fov` 40.0 ) 0.1 170.0 ) ) ) } {}
                        ? ( json_obj_has m `lens` ) { ( __key . p cam 7 t ( __num r m ws `lens` 0.0 ) ) } {}
                        ? ( json_obj_has m `focus` ) { ( __key . p cam 8 t ( __num r m ws `focus` 0.0 ) ) } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
}

@ __sky inout _Reading r inout Script p Json j → v {
    : s where `sky`
    ( __only r j where `color sun haze clouds mist stars aurora moves` )
    ? ( json_obj_has j `sun` ) {
        : ( Vec f ) a ?? ( json_obj_get j `sun` ) { T v → ( __nums r v `sky.sun` 2 ) F → ( vec_zeroed [f] 2 ) }
        = . p sun T
        = . p height ( vec_at [f] a 0 )
        = . p around ( vec_at [f] a 1 )
        = . . p scene sky ( sky_physical ( v3 0.0 1.0 0.0 ) ( __num r j where `haze` 2.0 ) )
    } {
        ? ( json_obj_has j `color` ) {
            = . p sun F
            = . . p scene sky ( sky_color ( __color r j where `color` ( v3_all 0.5 ) ) )
            : [s real [s | `haze` `clouds` `aurora`]
            ~ w real { ? ( json_obj_has j w ) { ( __wrong r ( string_data ( __sub where w ) ) `a sky of one colour has none: leave color out, or give it a sun` ) } {} }
        } { = . . . p scene sky haze ( __num r j where `haze` 2.0 ) }
    }
    = . . . p scene sky stars ( __num r j where `stars` 1.0 )
    = . . . p scene sky aurora ( __num r j where `aurora` 0.0 )
    ?? ( json_obj_get j `clouds` ) {
        T c → {
            ( __only r c `sky.clouds` `cover base top density size wind seed` )
            : ~ Clouds cl ( clouds_none )
            = . cl cover ( __num r c `sky.clouds` `cover` 0.4 )
            = . cl base ( __num r c `sky.clouds` `base` . cl base )
            = . cl top ( __num r c `sky.clouds` `top` . cl top )
            = . cl density ( __num r c `sky.clouds` `density` . cl density )
            = . cl size ( __num r c `sky.clouds` `size` . cl size )
            = . cl seed ( __seed r c `sky.clouds` 1 )
            = . p wind ( __vec3 r c `sky.clouds` `wind` ( v3 8.0 0.0 3.0 ) )
            = . . . p scene sky clouds cl
        }
        F → {}
    }
    ?? ( json_obj_get j `mist` ) {
        T c → {
            ( __only r c `sky.mist` `density base depth color` )
            : ~ Mist mi ( mist_none )
            = . mi density ( __num r c `sky.mist` `density` 0.002 )
            = . mi base ( __num r c `sky.mist` `base` 0.0 )
            = . mi depth ( __num r c `sky.mist` `depth` 30.0 )
            = . mi color ( __color r c `sky.mist` `color` . mi color )
            = . . . p scene sky mist mi
        }
        F → {}
    }
    ?? ( json_obj_get j `moves` ) {
        T list → {
            ? . p sun {} { ( __wrong r `sky.moves` `only a sky with a sun moves` ) }
            ? ( json_is_arr list ) {} { ( __wrong r `sky.moves` `a list of moments is meant to stand here` ) }
            : ~ i k 0
            ~ < k ( json_arr_len list ) {
                ?? ( json_arr_get list k ) {
                    T m → {
                        : String wk ( __nth `sky.moves` k )
                        : s ws ( string_data wk )
                        ( __only r m ws `t sun haze cover mist aurora` )
                        : f t ( __num r m ws `t` 0.0 )
                        ?? ( json_obj_get m `sun` ) { T v → { : ( Vec f ) a ( __nums r v ws 2 ) ( __key . p sky 0 t ( vec_at [f] a 0 ) ) ( __key . p sky 1 t ( vec_at [f] a 1 ) ) } F → {} }
                        ? ( json_obj_has m `haze` ) { ( __key . p sky 2 t ( __num r m ws `haze` 2.0 ) ) } {}
                        ? ( json_obj_has m `cover` ) { ( __key . p sky 3 t ( __num r m ws `cover` 0.4 ) ) } {}
                        ? ( json_obj_has m `mist` ) { ( __key . p sky 4 t ( __num r m ws `mist` 0.0 ) ) } {}
                        ? ( json_obj_has m `aurora` ) { ( __key . p sky 5 t ( __num r m ws `aurora` 0.0 ) ) } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
}

// ── the whole ──

@ __film inout _Reading r inout Script p Json j → v {
    : s where `film`
    ( __only r j where `size fps seconds paths quality shutter moments depth` )
    ?? ( json_obj_get j `size` ) {
        T v → {
            : ( Vec f ) a ( __nums r v `film.size` 2 )
            ? & & >= ( vec_at [f] a 0 ) 16.0 >= ( vec_at [f] a 1 ) 16.0 & <= ( vec_at [f] a 0 ) 8192.0 <= ( vec_at [f] a 1 ) 8192.0 {
                = . . p shot width # i ( vec_at [f] a 0 )
                = . . p shot height # i ( vec_at [f] a 1 )
            } { ( __wrong r `film.size` `a picture is 16 to 8192 pixels a side` ) }
        }
        F → {}
    }
    : f fps ( __num r j where `fps` 24.0 )
    ? & >= fps 1.0 <= fps 240.0 {
        = . . p shot num # i ( float_round * 1000.0 fps )
        = . . p shot den 1000
    } { ( __wrong r `film.fps` `1 to 240 pictures a second` ) }
    = . p seconds ( f_clamp ( __num r j where `seconds` 5.0 ) 0.0 86400.0 )
    = . . p shot paths # i ( f_clamp ( __num r j where `paths` 128.0 ) 1.0 65536.0 )
    = . . p shot crf ( f_clamp ( __num r j where `quality` 17.0 ) 1.0 51.0 )
    = . . p shot shutter ( f_clamp ( __num r j where `shutter` 0.5 ) 0.0 1.0 )
    = . . p shot moments # i ( f_clamp ( __num r j where `moments` 4.0 ) 1.0 256.0 )
    = . . p shot depth # i ( f_clamp ( __num r j where `depth` 8.0 ) 1.0 64.0 )
}

@ __look inout _Reading r inout Script p Json j → v {
    : s where `look`
    ( __only r j where `exposure auto contrast saturation warmth bloom vignette grain smooth` )
    : ~ Look l ( look_new )
    = . l exposure ( __num r j where `exposure` 0.0 )
    = . l contrast ( __num r j where `contrast` . l contrast )
    = . l saturation ( __num r j where `saturation` . l saturation )
    = . l warmth ( __num r j where `warmth` 0.0 )
    = . l bloom ( f_clamp ( __num r j where `bloom` . l bloom ) 0.0 1.0 )
    = . l vignette ( __num r j where `vignette` . l vignette )
    = . l grain ( __num r j where `grain` . l grain )
    = . l smooth ( __num r j where `smooth` . l smooth )
    = . . p shot auto ( __flag r j where `auto` T )
    = . p look l
}

@ __list inout _Reading r Json root s key → Json {
    ^ ?? ( json_obj_get root key ) {
        T v → { ? ( json_is_arr v ) {} { ( __wrong r key `a list is meant to stand here` ) } ( json_clone v ) }
        F → ( json_arr_new )
    }
}

// ── the made world, fires, what falls, sound ──

@ __world inout _Reading r inout Script p Json j b whole → v {
    : s where `world`
    ( __only r j where `seed view nth autumn snow relief peaks hills rivers trees wind wave clear` )
    : ~ SiteWish w ( site_wish ( __seed r j where 1 ) )
    : Plan d . w plan
    = . . w plan autumn ( f_clamp ( __num r j where `autumn` . d autumn ) 0.0 1.0 )
    = . . w plan relief ( f_clamp ( __num r j where `relief` . d relief ) 10.0 4000.0 )
    = . . w plan peaks ( f_clamp ( __num r j where `peaks` . d peaks ) 0.0 1.0 )
    = . . w plan hills ( f_clamp ( __num r j where `hills` . d hills ) 0.0 200.0 )
    = . . w plan rivers ( f_clamp ( __num r j where `rivers` . d rivers ) 0.0 50.0 )
    = . . w plan snow ( __num r j where `snow` . d snow )
    = . . w plan trees ( __num r j where `trees` . d trees )
    = . . w wild clear ( f_clamp ( __num r j where `clear` . . w wild clear ) 0.0 200.0 )
    = . w nth # i ( f_clamp ( __num r j where `nth` 0.0 ) 0.0 1000.0 )
    = . p wave ( f_clamp ( __num r j where `wave` 0.006 ) 0.0 0.2 )
    : V3 wind ( __vec3 r j where `wind` ( v3 2.0 0.0 0.7 ) )
    : String view ( __text r j where `view` `lake` )
    : s vs ( string_data view )
    ? != 0 ( nurl_str_eq vs `lake` ) {} {
        ? != 0 ( nurl_str_eq vs `ridge` ) { = . w sort @ Sort { Ridge } } {
            ? != 0 ( nurl_str_eq vs `river` ) { = . w sort @ Sort { River } } {
                ? != 0 ( nurl_str_eq vs `clearing` ) { = . w sort @ Sort { Clearing } } { ( __wrong r `world.view` `a view is lake, ridge, river or clearing` ) }
            }
        }
    }
    ? | ! whole > ( string_len . r why ) 0 { ^ } {}
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( __wrong r where `no graphics card, and no C++ compiler to do without one` ) ^ }
    // where the camera will be, twice a second
    : ( Vec V3 ) eyes ( vec_new [V3] )
    ? . p placed {
        : ~ i k 0
        ~ <= k # i ( f_min 2000.0 * 2.0 . p seconds ) { ( vec_push [V3] eyes ( __eye p * 0.5 # f k ) ) = k + k 1 }
    } {}
    : Site pl ( site_new kit . p scene w eyes )
    ? . p placed {} { = . p from . pl eye }
    ? | . p placed . p aimed {} { = . p to . pl to }
    : V3 blow ( aff_dir . pl at wind )
    = . . . p scene sky wind ( v2 . blow x . blow z )
    ( vec_push [Site] . p land pl )
}

@ __eye Script p f t → V3 { ^ ( v3 ( __value . p cam 0 t . . p from x ) ( __value . p cam 1 t . . p from y ) ( __value . p cam 2 t . . p from z ) ) }

// Fires in one script.
: i MOST_FIRES 8

@ __fire inout _Reading r inout Script p Json j s where → v {
    ( __only r j where `at size seed` )
    ? == ( vec_len [FireAsk] . p fires ) MOST_FIRES { ( __wrong r `fires` `at most eight: each takes a third of a gigabyte of the graphics card` ) } {}
    ? >= ( vec_len [FireAsk] . p fires ) MOST_FIRES { ^ } {}
    : V3 at ( __vec3 r j where `at` ( v3_zero ) )
    // (a fire stands on the land)
    : ~ f y . at y
    ~ q . p land { = y + y ( site_height q . at x . at z ) }
    ( vec_push [FireAsk] . p fires @ FireAsk { ( v3 . at x y . at z ) ( f_clamp ( __num r j where `size` 1.0 ) 0.05 20.0 ) ( __seed r j where 1 ) } )
}

@ __falling inout _Reading r inout Script p Json j s where → v {
    ( __only r j where `kind count box wind` )
    : String kind ( __text r j where `kind` `snow` )
    : s ks ( string_data kind )
    : ~ Falling k @ Falling { Snow }
    : ~ f many 200000.0
    ? != 0 ( nurl_str_eq ks `snow` ) {} {
        ? != 0 ( nurl_str_eq ks `rain` ) { = k @ Falling { Rain } } {
            ? != 0 ( nurl_str_eq ks `leaves` ) { = k @ Falling { Leaves } = many 300.0 } { ( __wrong r ( string_data ( __sub where `kind` ) ) `what falls is snow, rain or leaves` ) }
        }
    }
    : V3 box ( __vec3 r j where `box` ( v3 16.0 8.0 16.0 ) )
    ? & & & > . box x 0.1 > . box y 0.1 > . box z 0.1 < ( v3_len box ) 10000.0 {} { ( __wrong r ( string_data ( __sub where `box` ) ) `a box has three sides, in metres` ) }
    : ~ i all 0
    ~ x . p falling { = all + all . x count }
    : i count # i ( f_clamp ( __num r j where `count` many ) 1.0 1.0e7 )
    ? > + all count 2000000 { ( __wrong r ( string_data ( __sub where `count` ) ) `at most two million flakes, drops and leaves in one film` ) } {}
    ( vec_push [FallingAsk] . p falling @ FallingAsk { k count box ( __vec3 r j where `wind` ( v3 1.0 0.0 0.3 ) ) } )
}

@ __sound inout _Reading r inout Script p Json j → v {
    : s where `sound`
    ( __only r j where `file wind leaves stream fire birds room fade notes` )
    : ~ SoundAsk a ( __quiet )
    : String file ( __text r j where `file` `` )
    ? > ( string_len file ) 0 {
        = . a file ( __beside r `sound.file` ( string_data file ) )
        ? ( file_exists ( string_data . a file ) ) {
            ? == 0 ( string_len . r why ) { ?? ( wav_open ( string_data . a file ) ) { T _ → {} F why → { ( __wrong r `sound.file` ( string_data why ) ) } } } {}
        } { ( __wrong r `sound.file` `there is no such file` ) }
    } {}
    = . a wind ( f_clamp ( __num r j where `wind` 0.0 ) 0.0 1.0 )
    = . a leaves ( f_clamp ( __num r j where `leaves` 0.0 ) 0.0 1.0 )
    = . a stream ( f_clamp ( __num r j where `stream` 0.0 ) 0.0 1.0 )
    = . a fire ( f_clamp ( __num r j where `fire` 0.0 ) 0.0 1.0 )
    = . a birds ( f_clamp ( __num r j where `birds` 0.0 ) 0.0 1.0 )
    = . a room ( f_clamp ( __num r j where `room` 0.15 ) 0.0 1.0 )
    ?? ( json_obj_get j `fade` ) { T v → { : ( Vec f ) x ( __nums r v `sound.fade` 2 ) = . a fade_in ( f_max 0.0 ( vec_at [f] x 0 ) ) = . a fade_out ( f_max 0.0 ( vec_at [f] x 1 ) ) } F → {} }
    ?? ( json_obj_get j `notes` ) {
        T list → {
            ? ( json_is_arr list ) {} { ( __wrong r `sound.notes` `a list of notes is meant to stand here` ) }
            : ~ i k 0
            ~ < k ( json_arr_len list ) {
                ?? ( json_arr_get list k ) {
                    T m → {
                        : String wk ( __nth `sound.notes` k )
                        : s ws ( string_data wk )
                        ( __only r m ws `at long hz loud pan pad` )
                        ( vec_push [NoteAsk] . a notes @ NoteAsk {
                            ( f_max 0.0 ( __num r m ws `at` 0.0 ) ) ( f_clamp ( __num r m ws `long` 3.0 ) 0.01 3600.0 ) ( f_clamp ( __num r m ws `hz` 440.0 ) 10.0 20000.0 )
                            ( f_clamp ( __num r m ws `loud` 0.1 ) 0.0 1.0 ) ( f_clamp ( __num r m ws `pan` 0.0 ) -1.0 1.0 ) ( __flag r m ws `pad` F )
                        } )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    // (a note that is still heard at the end goes out, and does not break off)
    ? ( json_obj_has j `fade` ) {} { = . a fade_in 0.01 = . a fade_out 0.05 }
    ? > . p seconds SOUND_MOST { ( __wrong r where `a film with sound is at most half an hour long: join parts of it` ) } {}
    = . p sound a
}

// Seconds of sound that are made at once: 48000 pairs of numbers each.
: f SOUND_MOST 1800.0

// The things that fall, over the length of the film.
@ __let_fall inout _Reading r inout Script p ( Vec _Fall ) falls → v {
    : ~ b any F
    ~ x falls { ? . x falls { = any T } {} }
    ? any {} { ^ }
    : ~ Falls w ( falls_new )
    ~ q . p land {
        // (a hundred metres of land round the place)
        ?? ( falls_land w ( v3 -50.0 0.0 -50.0 ) 201 201 0.5 ( site_field q 201 0.5 ) 0.8 0.1 ) { T _ → {} F why → { ( __wrong r `world` ( string_data why ) ) } }
    }
    ~ x falls {
        : !v String done ? . x falls ( falls_drop w . p scene . x node . x drop ) ( falls_stand w . p scene . x node . . x drop friction . . x drop bounce )
        ?? done { T _ → {} F why → { ( __wrong r ( string_data . x where ) ( string_data why ) ) } }
    }
    ( falls_run w . p scene . p seconds )
}

// A script out of what it says; files it names lie in `dir`, and only there and below
// where it is `kept`: a script by somebody who may not read the rest of the disk. Not
// `whole`: it is only checked, and has no world and nothing that fell.
@ script_of Json root s dir b kept b whole → !Script String {
    : ~ _Reading r @ _Reading { ( string_new ) ( string_from dir ) kept 5.0 }
    ( __only r root `the script` `film look sky world materials things lights camera fires falling sound` )
    ? > ( string_len . r why ) 0 { ^ @ !Script String { F ( string_clone . r why ) } } {}
    : ~ Scene sc ( scene_new `script` )
    : i cam ( scene_put sc `camera` ( camera_at ( scene_camera sc ( camera_new `camera` 0.7 ) ) ) ( v3_zero ) )
    = . sc sky ( sky_physical ( v3 0.0 1.0 0.0 ) 2.0 )
    : ~ Script p @ Script {
        sc ( shot_new ) ( look_new ) 5.0 cam ( v3 0.0 1.6 6.0 ) ( v3 0.0 1.0 0.0 ) F F ( __moving CAM_TRACKS ) T 40.0 30.0 ( v3_zero ) ( __moving SKY_TRACKS )
        ( vec_new [Site] ) F 0.0 ( vec_new [FireAsk] ) ( vec_new [FallingAsk] ) ( __quiet )
    }
    ?? ( json_obj_get root `film` ) { T j → { ( __film r p j ) } F → {} }
    = . r seconds . p seconds
    ?? ( json_obj_get root `look` ) { T j → { ( __look r p j ) } F → {} }
    ?? ( json_obj_get root `sky` ) { T j → { ( __sky r p j ) } F → {} }
    ?? ( json_obj_get root `camera` ) { T j → { ( __camera r p j ) } F → {} }
    ?? ( json_obj_get root `world` ) { T j → { ( __world r p j whole ) } F → {} }
    ?? ( json_obj_get root `materials` ) {
        T j → {
            ? ( json_is_obj j ) {} { ( __wrong r `materials` `a table is meant to stand here` ) }
            : ( Vec String ) names ( json_obj_keys j )
            ~ n names {
                ?? ( json_obj_get j ( string_data n ) ) {
                    T m → {
                        : String w ( __sub `materials` ( string_data n ) )
                        : Material mt ( __material r . p scene m ( string_data w ) ( string_data n ) )
                        : i _k ( scene_material . p scene mt )
                    }
                    F → {}
                }
            }
        }
        F → {}
    }
    : ( Vec _Fall ) falls ( vec_new [_Fall] )
    : Json things ( __list r root `things` )
    : ~ i k 0
    ~ < k ( json_arr_len things ) {
        ?? ( json_arr_get things k ) { T j → { : String w ( __nth `things` k ) ( __thing r . p scene j ( string_data w ) . p land falls ) } F → {} }
        = k + k 1
    }
    : Json lights ( __list r root `lights` )
    = k 0
    ~ < k ( json_arr_len lights ) {
        ?? ( json_arr_get lights k ) { T j → { : String w ( __nth `lights` k ) ( __light r . p scene j ( string_data w ) . p land ) } F → {} }
        = k + k 1
    }
    : Json fires ( __list r root `fires` )
    = k 0
    ~ < k ( json_arr_len fires ) {
        ?? ( json_arr_get fires k ) { T j → { : String w ( __nth `fires` k ) ( __fire r p j ( string_data w ) ) } F → {} }
        = k + k 1
    }
    : Json falling ( __list r root `falling` )
    = k 0
    ~ < k ( json_arr_len falling ) {
        ?? ( json_arr_get falling k ) { T j → { : String w ( __nth `falling` k ) ( __falling r p j ( string_data w ) ) } F → {} }
        = k + k 1
    }
    ?? ( json_obj_get root `sound` ) { T j → { ( __sound r p j ) } F → {} }
    ? & whole == ( string_len . r why ) 0 { ( __let_fall r p falls ) } {}
    ? > ( string_len . r why ) 0 { ^ @ !Script String { F ( string_clone . r why ) } } {}
    ^ @ !Script String { T p }
}

@ __of_toml TomlValue v → Json {
    ?? v {
        TStr x → { ^ ( json_str_lit ( string_data x ) ) }
        TInt x → { ^ ( json_int x ) }
        TFloat x → { ^ ( json_float x ) }
        TBool x → { ^ ( json_bool x ) }
        TArr xs → {
            : Json a ( json_arr_new )
            ~ x xs { : b _p ( json_arr_push a ( __of_toml x ) ) }
            ^ a
        }
        TTable es → {
            : Json o ( json_obj_new )
            ~ e es { : b _p ( json_obj_set o ( string_data . e key ) ( __of_toml . e value ) ) }
            ^ o
        }
    }
}

// A script's text, JSON where it begins with `{`, else TOML.
@ script_parse s text → !Json String {
    : ( Slice u ) t ( slice_of_str text )
    : ~ i k 0
    ~ & < k ( slice_len [u] t ) <= ( slice_byte t k ) 32 { = k + k 1 }
    ? & < k ( slice_len [u] t ) == ( slice_byte t k ) 123 {
        ^ ?? ( json_parse text ) { T j → @ !Json String { T j } F e → @ !Json String { F ( json_format_error e ) } }
    } {}
    ^ ?? ( toml_parse text ) { T v → @ !Json String { T ( __of_toml v ) } F e → @ !Json String { F ( toml_error text ) } }
}

@ script_read s path b whole → !Script String {
    : String text ?? ( read_file path ) { T x → x F _ → { ^ @ !Script String { F ( string_from `the script cannot be read` ) } } }
    : Json j \ ( script_parse ( string_data text ) )
    ^ ( script_of j ( string_data ( path_dirname path ) ) F whole )
}

// The fires and what falls, put into the scene the film is made of.
@ script_alive Script p inout Scene sc → Alive {
    : Alive a @ Alive { ( vec_new [Hearth] ) ( vec_new [Shower] ) }
    ? == 0 + ( vec_len [FireAsk] . p fires ) ( vec_len [FallingAsk] . p falling ) { ^ a } {}
    : GpuKit kit ( gk_open_best )
    ~ x . p fires {
        : Hearth h ( hearth_new kit sc . x at . x size . x seed )
        : ~ SceneNode n ( mem_dup ( vec_at [SceneNode] . sc nodes . h node ) )
        ~ q . p land { = . n parent . q hub }
        ( vec_put [SceneNode] . sc nodes . h node n )
        ( vec_push [Hearth] . a fires h )
    }
    ~ x . p falling {
        : ~ V3 wind . x wind
        ~ q . p land { = wind ( aff_dir . q at wind ) }
        ( vec_push [Shower] . a showers ( shower_new kit sc . x kind . x count . x box wind ) )
    }
    ^ a
}

// The scene and the look at t seconds; the camera's node, or -1: a fire or what falls could
// not be followed there.
@ script_at Script p inout Alive a inout Scene sc inout Look l f t → i {
    = l . p look
    : Moving c . p cam
    : ~ V3 from ( __eye p t )
    : ~ V3 to ( v3 ( __value c 3 t . . p to x ) ( __value c 4 t . . p to y ) ( __value c 5 t . . p to z ) )
    : Camera was ( vec_at [Camera] . . p scene cameras 0 )
    : ~ Camera cm ( mem_dup was )
    = . cm yfov ( __value c 6 t . was yfov )
    = . cm lens ( __value c 7 t . was lens )
    // (with no focus said, what the camera looks at is sharp)
    : f sharp ( __value c 8 t . was focus )
    = . cm focus ? > sharp 0.0 sharp ( f_max 0.01 ( v3_dist from to ) )
    ( vec_put [Camera] . sc cameras 0 cm )
    ~ q . p land {
        ? . p rides {
            : f y ( site_walk q . from x . from z )
            = . from y + . from y y
            = . to y + . to y y
        } {}
        = from ( aff_point . q at from )
        = to ( aff_point . q at to )
        : ~ Ground g ( mem_dup ( vec_at [Ground] . sc grounds 0 ) )
        = . . g wet time t
        = . . g wet wave . p wave
        ( vec_put [Ground] . sc grounds 0 g )
        = . . sc sky wind_time t
    }
    ( scene_aim sc . p camera from to )
    ? ( script_live a sc from t ) {} { ^ -1 }
    ? . p sun {
        : Moving k . p sky
        : f h ( __rad ( __value k 0 t . p height ) )
        : ~ f around ( __rad ( __value k 1 t . p around ) )
        ~ q . p land { = around + around . q around }
        = . . sc sky sun ( v3 * ( float_cos h ) ( float_sin around ) ( float_sin h ) - 0.0 * ( float_cos h ) ( float_cos around ) )
        : Sky s0 . . p scene sky
        = . . sc sky haze ( __value k 2 t . s0 haze )
        = . . . sc sky clouds cover ( __value k 3 t . . s0 clouds cover )
        = . . . sc sky clouds move ( v3_scale . p wind t )
        = . . . sc sky mist density ( __value k 4 t . . s0 mist density )
        = . . sc sky aurora ( __value k 5 t . s0 aurora )
        = . . sc sky aurora_time t
    } {}
    ^ . p camera
}

// Fires and what falls, as they are at t. F when the device failed.
@ script_live inout Alive a inout Scene sc V3 eye f t → b {
    : ~ b good T
    : ~ i k 0
    : i n ( vec_len [Hearth] . a fires )
    ~ < k n {
        : ~ Hearth h ?? ( vec_pop [Hearth] . a fires ) { T v → v F → { ^ F } }
        ? ( hearth_at h sc t ) {} { = good F }
        ( vec_insert [Hearth] . a fires 0 h )
        = k + k 1
    }
    = k 0
    : i m ( vec_len [Shower] . a showers )
    ~ < k m {
        : ~ Shower w ?? ( vec_pop [Shower] . a showers ) { T v → v F → { ^ F } }
        ? ( shower_at w sc eye t ) {} { = good F }
        ( vec_insert [Shower] . a showers 0 w )
        = k + k 1
    }
    ^ good
}

// The sound of a script's film: nothing where it asks for none.
@ script_sound Script p → !( Vec f ) String {
    : SoundAsk a . p sound
    : f all . p seconds
    ? & & == ( string_len . a file ) 0 == ( vec_len [NoteAsk] . a notes ) 0 <= + + + + . a wind . a leaves . a stream . a fire . a birds 0.0 { ^ @ !( Vec f ) String { T ( vec_new [f] ) } } {}
    : ~ Mix m ( mix_new all )
    ? > . a wind 0.0 { ( sound_wind m 1 0.0 all . a wind ) } {}
    ? > . a leaves 0.0 { ( sound_leaves m 2 0.0 all . a leaves ) } {}
    ? > . a stream 0.0 { ( sound_stream m 3 0.0 all . a stream ) } {}
    ? > . a fire 0.0 { ( sound_fire m 4 0.0 all . a fire ) } {}
    ? > . a birds 0.0 {
        : ~ f t ( rand_between 70 0 0.2 1.5 )
        : ~ i k 1
        ~ < t - all 1.0 {
            ( sound_bird m + 40 % * k 7 5 t * . a birds ( rand_between 72 k 0.2 0.8 ) ( rand_between 73 k -0.9 0.9 ) )
            = t + t ( rand_between 71 k 0.6 2.4 )
            = k + k 1
        }
    } {}
    ~ x . a notes { ? . x pad { ( note_pad m . x at . x long . x hz . x loud . x pan ) } { ( note_key m . x at . x long . x hz . x loud . x pan ) } }
    ? > . a room 0.0 { ( mix_room m . a room 2.4 ) } {}
    ? > ( string_len . a file ) 0 {
        : Wav w \ ( wav_read ( string_data . a file ) )
        ( mix_wav m w 0.0 1.0 )
    } {}
    ( mix_ends m . a fade_in . a fade_out )
    ^ @ !( Vec f ) String { T ( mix_out m ) }
}

// The film of a script; how many pictures it has.
@ script_film Script p s path → !i String {
    : ( Vec f ) sound \ ( script_sound p )
    : ~ Studio st \ ( studio_open path . p shot ? > ( vec_len [f] sound ) 0 SOUND_RATE 0 )
    ? > ( vec_len [f] sound ) 0 { \ ( studio_sound st sound ) } {}
    : ~ Scene sc ( mem_dup . p scene )
    : ~ Alive a ( script_alive p sc )
    \ ( studio_shot st sc . p seconds \ inout Scene s inout Look l f t → i { ^ ( script_at p a s l t ) } )
    ^ ( studio_close st )
}

@ script_still Script p f t → !Image String {
    : ~ Scene sc ( mem_dup . p scene )
    : ~ Alive a ( script_alive p sc )
    // (a moment of the film: fires and snow are followed there from its beginning)
    : f at ? > t 0.0 ( f_min t . p seconds ) 0.0
    ^ ( studio_still . p shot sc at \ inout Scene s inout Look l f x → i { ^ ( script_at p a s l x ) } )
}
