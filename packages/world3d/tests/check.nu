// tests/check.nu — scripts, falling, sound, and fires that go back in time.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/script.nu`
$ `src/fly_wire.nu`

: Tally { i bad }

@ __ok inout Tally t b good s what → v {
    ( nurl_print ? good `ok   ` `FAIL ` ) ( nurl_println what )
    ? good {} { = . t bad + . t bad 1 }
}

@ __why s text → String {
    : Json j ?? ( script_parse text ) { T x → x F why → { ^ why } }
    ^ ?? ( script_of j `.` T T ) { T _ → ( string_from `nothing` ) F why → why }
}

@ __says inout Tally t s text s part s what → v {
    : String w ( __why text )
    : b good >= ( slice_find_bytes ( string_bytes w ) 0 ( slice_of_str part ) ) 0
    ( __ok t good what )
    ? good {} { ( nurl_print `     it said: ` ) ( nurl_println ( string_data w ) ) }
}

@ __script s text → Script {
    : Json j ?? ( script_parse text ) { T x → x F _ → ( json_obj_new ) }
    ^ ?? ( script_of j `.` T T ) { T p → p F why → { ( nurl_eprintln ( string_data why ) ) ( __script `{}` ) } }
}

// Where the node of that name is at t.
@ __at Script p s name f t → V3 { ^ . ( vec_at [Aff] . ( pose_all . p scene t ) world ( scene_find . p scene name ) ) t }

@ __near f a f b f within → b { ^ <= ( float_abs - a b ) within }

@ __warmth Volume v → f { : ~ f o 0.0 ~ x . v heat { = o + o # f x } ^ o }

@ __num Json j s key → i { ^ ?? ( json_obj_get j key ) { T v → ?? ( json_num_as_f v ) { T x → # i x F → -1 } F → -1 } }

// Two bytes, the lower one first.
@ __two ( Vec u ) b i at → i { ^ + # i ( vec_at [u] b at ) * 256 # i ( vec_at [u] b + at 1 ) }

// The list `name`, piece `k` of the wire, laid back in records of `wide` bytes as the page does
// it: is it what it was?
@ __comes_back FlyPack w ( Vec u ) b Json j ( Vec i ) long i from i k s name i wide → b {
    : ~ i at from
    : ~ i q 0
    ~ < q k { = at + at ( vec_at [i] long q ) = q + q 1 }
    ^ ?? ( zlib_decompress ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] b ) at ( vec_at [i] long k ) ) ) ) {
        T s0 → {
            : i n / ( vec_len [u] s0 ) wide
            // (whole, too: a list ends where the next one begins, and the last where all of it does)
            ? != n / - ? < + k 1 ( vec_len [i] . w starts ) ( vec_at [i] . w starts + k 1 ) ( vec_len [u] . w data ) ( vec_at [i] . w starts k ) wide { ^ F } {}
            : i to ( __num j name )
            = q 0
            ~ < q * n wide {
                ? != ( vec_at [u] s0 + * % q wide n / q wide ) ( vec_at [u] . w data + to q ) { ^ F } {}
                = q + q 1
            }
            > n 0
        }
        F _ → F
    }
}

// The same world made small: heights come back to the last bit, and trees are as many.
@ __wired inout Tally t FlyPack w → v {
    : ( Vec u ) b ( fly_wire w )
    : i head + ( __two b 0 ) * 65536 ( __two b 2 )
    ( __ok t < * 3 ( vec_len [u] b ) ( vec_len [u] . w data ) `on the way it is less than a third` )
    ?? ( json_parse_slice ( slice_window [u] ( slice_from_vec [u] b ) 4 head ) ) {
        T j → {
            : ( Vec i ) long ( vec_new [i] )
            ?? ( json_obj_get j `wire` ) { T v → { : ~ i k 0 ~ < k ( json_arr_len v ) { ?? ( json_arr_get v k ) { T x → { ( vec_push [i] long ( json_as_int x ) ) } F → {} } = k + k 1 } } F → {} }
            : ~ i sum + 4 head
            ~ x long { = sum + sum x }
            ( __ok t & == 13 ( vec_len [i] long ) == sum ( vec_len [u] b ) `its lists fill it` )
            ( __ok t == ( __num j `whole` ) ( vec_len [u] . w data ) `it says how long it was` )
            ( __ok t ( __comes_back w b j long + 4 head 6 `site` 2 ) `the soil comes back as the page lays it` )
            ( __ok t ( __comes_back w b j long + 4 head 7 `beyond` 20 ) `and the mountains beyond` )
            ( __ok t ( __comes_back w b j long + 4 head 8 `beyond_idx` 4 ) `and their corners` )
            ( __ok t ( __comes_back w b j long + 4 head 10 `tree_from` 4 ) `and which trees a square has` )
            ( __ok t ( __comes_back w b j long + 4 head 12 `boulders` 8 ) `and where the large stones lie` )
            : i n . w n
            ?? ( zlib_decompress ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] b ) + 4 head ( vec_at [i] long 0 ) ) ) ) {
                T s0 → {
                    : ( Vec i ) up ( vec_zeroed [i] n )
                    : ( Vec i ) corners ( vec_zeroed [i] 1 )
                    : ~ b same == ( vec_len [u] s0 ) * 2 * n n
                    : ~ i k 0
                    ~ & same < k * n n {
                        : i x % k n
                        : i z + # i ( vec_at [u] s0 k ) * 256 # i ( vec_at [u] s0 + * n n k )
                        : i d ? == & z 1 1 - 0 / + z 1 2 / z 2
                        : i left ? > x 0 ( vec_at [i] up - x 1 ) 0
                        // (`up` has this row's numbers to the left of x, so the corner is kept aside)
                        : i corner ? > x 0 ( vec_at [i] corners 0 ) 0
                        : i over ( vec_at [i] up x )
                        : i v & + - + left over corner d 65535
                        ( vec_put [i] corners 0 over )
                        ( vec_put [i] up x v )
                        ? != v ( __two . w data * 2 k ) { = same F } {}
                        = k + k 1
                    }
                    ( __ok t same `and its heights come back as they were` )
                }
                F _ → { ( __ok t F `its heights open` ) }
            }
        }
        F _ → { ( __ok t F `it begins with JSON` ) }
    }
}

// A small world as it goes out to the page that flies.
@ __flown inout Tally t GpuKit kit → v {
    : ~ Plan p ( fly_plan 7 )
    = . p n 512
    = . p size 2048.0
    : ( Vec u ) b ( fly_pack kit p )
    ( __wired t ( fly_world kit p ) )
    : i head + ( __two b 0 ) * 65536 ( __two b 2 )
    ?? ( json_parse_slice ( slice_window [u] ( slice_from_vec [u] b ) 4 head ) ) {
        T j → {
            : i from + 4 head
            : i trees ( __num j `trees` )
            : i squares ( __num j `squares` )
            : i at + from ( __num j `tree_at` )
            ( __ok t & == 7 ( __num j `seed` ) == 0 % from 16 `a packed world says what it is` )
            : i stones ( __num j `boulder_count` )
            : i lies + from ( __num j `boulders` )
            ( __ok t & & > trees 1000 > stones 20 & <= + at * 8 trees lies == ( vec_len [u] b ) + lies * 8 stones `and ends with its last stone` )
            : i last + + from ( __num j `tree_from` ) * 4 * squares squares
            ( __ok t == trees + ( __two b last ) * 65536 ( __two b + last 2 ) `each tree has its square` )
            : ( Vec Json ) forms ?? ( json_obj_get j `forms` ) { T v → { : ( Vec Json ) all ( vec_new [Json] ) : ~ i k 0 ~ < k ( json_arr_len v ) { ?? ( json_arr_get v k ) { T x → { ( vec_push [Json] all ( mem_dup x ) ) } F → {} } = k + k 1 } all } F → ( vec_new [Json] ) }
            : ~ b known == 57 ( vec_len [Json] forms )
            : ~ i k 0
            ~ < k trees { ? >= # i ( vec_at [u] b + + at * 8 k 4 ) ( vec_len [Json] forms ) { = known F break } {} = k + k 1 }
            ( __ok t known `and a form that is there` )
            // heights lie between the lowest and the highest that are said
            : ~ i lo 65535
            : ~ i hi 0
            = k 0
            ~ < k * 512 512 { : i y ( __two b + + from ( __num j `height` ) * 2 k ) ? < y lo { = lo y } {} ? > y hi { = hi y } {} = k + k 1 }
            ( __ok t & & > lo 0 < hi 65535 > hi 60000 `the land fills its two bytes` )
            ( __ok t ( slice_bytes_eq ( slice_from_vec [u] b ) ( slice_from_vec [u] ( fly_pack kit p ) ) ) `the same world again` )
        }
        F _ → { ( __ok t F `a packed world begins with JSON` ) }
    }
}

@ main → i {
    : ~ Tally t @ Tally { 0 }

    // ── what is wrong is said, and where ──
    ( __says t `{}` `nothing` `an empty script is a script` )
    ( __says t `{"film": {"sise": [1, 2]}}` `film: there is no 'sise' here; there is: size` `a key nobody knows` )
    ( __says t `{"materials": {"a": {"base": "red"}}}` `materials.a.base: a colour is` `a colour that is none` )
    ( __says t `{"things": [{"shape": "box", "material": "gold"}]}` `things[0].material: there is no material` `a material that is not there` )
    ( __says t `{"things": [{"shape": "egg"}]}` `things[0].shape: a shape is box` `a shape nobody knows` )
    ( __says t `{"things": [{"name": "a", "shape": "box"}, {"of": "a", "shape": "box", "falls": true}]}` `is on no other` `what falls hangs on nothing` )
    ( __says t `{"world": {"view": "sea"}}` `world.view: a view is lake` `a view nobody knows` )
    ( __says t `{"falling": [{"kind": "frogs"}]}` `falling[0].kind: what falls is` `what does not fall from the sky` )
    ( __says t `{"sound": {"file": "nothing.wav"}}` `sound.file: there is no such file` `a sound that is not there` )
    ( __says t `[film\nfps = 3` `line 1, column 6` `a text that is no script` )

    // ── numbers and files that would do harm ──
    ( __says t `{"fires": [{}, {}, {}, {}, {}, {}, {}, {}, {}]}` `at most eight` `more fires than there is room for` )
    ( __says t `{"things": [{"shape": "box", "size": 1e40}]}` `things[0].size: this number is too large` `a box as large as nothing is` )
    ( __says t `{"things": [{"shape": "box", "moves": [{"t": 0, "at": [0, 0, 0]}, {"t": 1e300, "at": [1, 0, 0]}]}]}` `this number is too large` `a move that takes for ever` )
    ( __says t `{"things": [{"shape": "box", "moves": [{"t": 0, "at": [0, 0, 0]}, {"t": 1e7, "at": [1, 0, 0]}]}]}` `nothing` `a move longer than the film costs no more than the film` )
    ( __says t `{"fires": [{"seed": 1e30}]}` `fires[0].seed: this number is too large` `a seed that is no whole number any more` )
    ( __says t `{"lights": [{"power": -9}]}` `lights[0].power: a lamp takes no light away` `a lamp of less than nothing` )
    ( __says t `{"falling": [{"count": 1500000}, {"count": 1500000}]}` `at most two million` `more snow than there is room for` )
    ( __says t `{"film": {"seconds": 86400}, "sound": {"wind": 0.1}}` `at most half an hour` `a day of wind` )
    ( __says t `{"sky": {"color": "#102030", "moves": [{"t": 0, "sun": [1, 2]}]}}` `only a sky with a sun moves` `a plain sky does not move` )
    ( __says t `{"materials": {"m": {"picture": "../../world3d/README.md"}}}` `only files in the server's own directory` `a picture from above the directory` )
    ( __says t `{"materials": {"m": {"picture": "/etc/passwd"}}}` `only files in the server's own directory` `a picture from the root` )
    ( __says t `{"things": [{"model": "../model.glb"}]}` `only files in the server's own directory` `a model from above the directory` )
    ( __says t `{"sound": {"file": "/etc/passwd"}}` `only files in the server's own directory` `a sound from the root` )
    ( __says t `{"things": [{"shape": "plane", "size": 20, "stands": true}, {"shape": "sphere", "at": [0, 3, 0], "falls": true}]}` `nothing` `a sheet is a floor` )

    ( __says t `{"things": [{"stands": true}]}` `things[0]: what falls or stands has a shape or a model` `nothing at all cannot stand` )
    ( __says t `{"things": [{"shape": "plane", "falls": true}]}` `a plane has no body` `a plane does not fall` )
    ( __says t `{"sky": {"sun": [9, 9], "moves": 5}}` `sky.moves: a list of moments` `moves that are no list` )
    ( __says t `{"sky": {"color": "#102030", "clouds": {"cover": 1}}}` `sky.clouds: a sky of one colour has none` `clouds in a sky of one colour` )
    ( __says t `[sky]\nsun = [28.0 -50.0]` `line 2, column` `TOML that is wrong says where` )
    ( __ok t == 10.0 . . . ( __script `{"sky": {"haze": 10}}` ) scene sky haze `haze without a sun of its own` )
    : ~ Alive none @ Alive { ( vec_new [Hearth] ) ( vec_new [Shower] ) }
    : Script fp ( __script `{"camera": {"from": [0, 0, 5], "to": [0, 0, 0], "moves": [{"t": 0, "focus": 0}]}}` )
    : ~ Scene fs ( mem_dup . fp scene )
    : ~ Look fl ( look_new )
    : i _fc ( script_at fp none fs fl 0.0 )
    ( __ok t ( __near . ( vec_at [Camera] . fs cameras 0 ) focus 5.0 1.0e-9 ) `a focus of 0 is what the camera looks at, in moves too` )
    : Script lp ( __script `{"film": {"seconds": 36000}, "things": [{"name": "a", "shape": "box", "moves": [{"t": 0, "at": [0, 0, 0]}, {"t": 0.9, "at": [0, 0, 0]}, {"t": 1.1, "at": [5, 0, 0]}, {"t": 36000, "at": [5, 0, 0]}]}]}` )
    ( __ok t & ( __near . ( __at lp `a` 0.5 ) x 0.0 1.0 ) ( __near . ( __at lp `a` 1.1 ) x 5.0 0.01 ) `a quick move in a film of hours` )

    // ── a model falls, and holds ──
    : ~ Scene table ( scene_new `table` )
    : i tm ( scene_mesh table ( mesh_of_part `top` ( shape_box ( v3 2.0 0.2 2.0 ) ) -1 ) )
    : i _t ( scene_put table `top` ( mesh_at tm ) ( v3 0.0 0.9 0.0 ) )
    : b saved ?? ( model_save table `check_table.glb` ) { T _ → T F _ → F }
    : Script mp ( __script `{"film": {"seconds": 3}, "things": [
        {"name": "floor", "shape": "box", "size": [20, 1, 20], "at": [0, -0.5, 0], "stands": true},
        {"name": "table", "model": "check_table.glb", "stands": true},
        {"name": "ball", "shape": "sphere", "size": 0.5, "at": [0, 3, 0], "falls": true},
        {"name": "loose", "model": "check_table.glb", "at": [6, 2, 0], "falls": true, "bounce": 0}]}` )
    ( __ok t & saved ( __near . ( __at mp `ball` 3.0 ) y 1.25 0.03 ) `a ball comes to rest on a model` )
    ( __ok t ( __near . ( __at mp `loose` 3.0 ) y -0.8 0.03 ) `a model falls with all it shows` )
    : Script dyed ( __script `{"materials": {"red": {"base": "#ff0000"}}, "things": [{"model": "check_table.glb", "material": "red"}, {"model": "check_table.glb"}]}` )
    : i named . ( vec_at [Part] . ( vec_at [Mesh] . . dyed scene meshes 0 ) parts 0 ) material
    : i own . ( vec_at [Part] . ( vec_at [Mesh] . . dyed scene meshes 1 ) parts 0 ) material
    ( __ok t & >= named 0 != named own `a model takes the material that is named, and has its own without one` )
    : !v IoErr _gone ( file_delete `check_table.glb` )

    // ── under parents of their own ──
    : ~ Scene two ( scene_new `two` )
    : i slab ( scene_put two `floor` ( mesh_at ( scene_mesh two ( mesh_of_part `floor` ( shape_box ( v3 4.0 1.0 4.0 ) ) -1 ) ) ) ( v3 10.0 -0.5 0.0 ) )
    : ~ SceneNode hub ( scene_node_new `hub` -1 ( nothing ) )
    = . hub t ( v3 10.0 0.0 0.0 )
    = . hub r ( quat_axis ( v3 0.0 1.0 0.0 ) 1.5707963267948966 )
    : i under ( scene_node two hub )
    : ~ SceneNode bn ( scene_node_new `ball` under ( mesh_at ( scene_mesh two ( mesh_of_part `ball` ( shape_sphere 0.5 24 ) -1 ) ) ) )
    = . bn t ( v3 0.0 2.0 1.0 )
    : i ball ( scene_node two bn )
    : ~ Falls fw ( falls_new )
    : b put1 ?? ( falls_stand fw two slab 0.6 0.0 ) { T _ → T F _ → F }
    : ~ Drop bd ( drop_new )
    = . bd bounce 0.0
    : b put2 ?? ( falls_drop fw two ball bd ) { T _ → T F _ → F }
    ( falls_run fw two 2.0 )
    : V3 rest . ( vec_at [Aff] . ( pose_all two 2.0 ) world ball ) t
    ( __ok t & & put1 put2 < ( v3_dist rest ( v3 11.0 0.5 0.0 ) ) 0.03 `a floor in the world stops a ball under a parent` )
    : ~ SceneNode deep ( scene_node_new `deep` under ( mesh_at 0 ) )
    : i dn ( scene_node two deep )
    : i deeper ( scene_node two ( scene_node_new `deeper` dn ( mesh_at 0 ) ) )
    ( __ok t ?? ( falls_drop fw two deeper bd ) { T _ → F F _ → T } `a parent under a parent is refused` )
    // four corners of a cube are no cube
    : ~ Part tet ( part_new -1 )
    ( push3 . tet pos ( v3 0.5 0.5 0.5 ) ) ( push3 . tet pos ( v3 0.5 -0.5 -0.5 ) ) ( push3 . tet pos ( v3 -0.5 0.5 -0.5 ) ) ( push3 . tet pos ( v3 -0.5 -0.5 0.5 ) )
    ( part_tri tet 0 1 2 ) ( part_tri tet 0 3 1 ) ( part_tri tet 0 2 3 ) ( part_tri tet 1 3 2 )
    : ~ Scene ts ( scene_new `tet` )
    : i tf ( scene_put ts `floor` ( mesh_at ( scene_mesh ts ( mesh_of_part `floor` ( shape_box ( v3 9.0 1.0 9.0 ) ) -1 ) ) ) ( v3 0.0 -0.5 0.0 ) )
    : i tn ( scene_put ts `tet` ( mesh_at ( scene_mesh ts ( mesh_of_part `tet` tet -1 ) ) ) ( v3 0.0 1.0 0.0 ) )
    : ~ Falls tw ( falls_new )
    : b put3 ?? ( falls_stand tw ts tf 0.6 0.0 ) { T _ → T F _ → F }
    // (a little spin, or it stands on its edge)
    = . bd spin ( v3 0.7 0.0 0.4 )
    : b put4 ?? ( falls_drop tw ts tn bd ) { T _ → T F _ → F }
    ( falls_run tw ts 3.0 )
    // (it lies on a side: its middle is a quarter of its height up, 0.2887)
    ( __ok t & & put3 put4 ( __near . . ( vec_at [Aff] . ( pose_all ts 3.0 ) world tn ) t y 0.2887 0.03 ) `a tetrahedron lies on its side, not on a box` )

    // ── falling ──
    : s text `{"film": {"seconds": 4}, "things": [
        {"name": "floor", "shape": "box", "size": [20, 1, 20], "at": [0, -0.5, 0], "stands": true},
        {"name": "ball", "shape": "sphere", "size": 1, "at": [0, 3, 0], "falls": true},
        {"name": "cone", "shape": "cone", "size": [1, 1, 1], "at": [4, 0.5, 0], "falls": true, "bounce": 0},
        {"name": "slab", "shape": "box", "size": [1, 0.5, 2], "at": [-4, 2, 0], "falls": true, "bounce": 0}]}`
    : Script p ( __script text )
    ( __ok t ( __near . ( __at p `ball` 0.0 ) y 3.0 0.01 ) `the ball begins where it is put` )
    ( __ok t ( __near . ( __at p `ball` 0.5 ) y - 3.0 * 0.5 * 9.81 0.25 0.05 ) `and falls as things fall` )
    ( __ok t ( __near . ( __at p `ball` 4.0 ) y 0.5 0.02 ) `it comes to rest on the floor` )
    ( __ok t ( __near . ( __at p `cone` 4.0 ) y 0.0 0.02 ) `a cone stands on its foot` )
    ( __ok t ( __near . ( __at p `slab` 4.0 ) y 0.25 0.02 ) `a slab lies flat` )
    : Script p2 ( __script text )
    ( __ok t == 0.0 ( v3_dist ( __at p `ball` 1.37 ) ( __at p2 `ball` 1.37 ) ) `the same script falls the same way` )

    // ── sound ──
    : Script q ( __script `{"film": {"seconds": 3}, "sound": {"wind": 0.5, "birds": 1, "fire": 1, "stream": 1, "leaves": 1, "fade": [0.5, 1], "notes": [{"at": 1, "hz": 220, "loud": 1}, {"at": 0, "hz": 110, "loud": 1, "pad": true}]}}` )
    : ( Vec f ) a ?? ( script_sound q ) { T v → v F _ → ( vec_new [f] ) }
    ( __ok t == ( vec_len [f] a ) * 6 SOUND_RATE `three seconds of two channels` )
    : ~ f top 0.0
    : ~ f power 0.0
    ~ x a { = top ( f_max top ( float_abs x ) ) = power + power * x x }
    ( __ok t & <= top 1.0 > power 1.0 `loud, and never above 1` )
    ( __ok t & == 0.0 ( vec_at [f] a 0 ) < ( float_abs ( vec_at [f] a - ( vec_len [f] a ) 1 ) ) 0.001 `it begins and ends in silence` )
    ( __ok t ?? ( script_sound ( __script `{}` ) ) { T v → == 0 ( vec_len [f] v ) F _ → F } `no sound where none is asked for` )
    : ( Vec f ) tone ( vec_new [f] )
    : ~ i k 0
    ~ < k 8000 { ( vec_push [f] tone ( float_sin * 0.3454 # f k ) ) = k + k 1 }
    : ~ Mix m ( mix_new 2.0 )
    ( mix_wav m @ Wav { tone 1 8000 16 } 0.5 0.5 )
    : ( Vec f ) o ( mix_out m )
    : ~ f before 0.0
    : ~ f during 0.0
    = k 0
    ~ < k ( vec_len [f] o ) {
        : f x ( vec_at [f] o k )
        ? < k 47000 { = before + before * x x } {}
        ? & >= k 52800 < k 124800 { = during + during * x x } {}
        = k + k 1
    }
    ( __ok t & < before 0.01 ( __near / during 72000.0 0.125 0.005 ) `a recording at another rate, half as loud, half a second in` )

    // one sample that is no number
    : ( Vec f ) hurt ( vec_new [f] )
    = k 0
    ~ < k 800 { ( vec_push [f] hurt 0.5 ) = k + k 1 }
    ( vec_put [f] hurt 400 / 0.0 0.0 )
    : ~ Mix hm ( mix_new 0.1 )
    ( mix_wav hm @ Wav { hurt 1 8000 32 } 0.0 1.0 )
    : ~ i lost 0
    : ( Vec f ) healed ( mix_out hm )
    ~ x healed { ? == x x {} { = lost + lost 1 } }
    ( __ok t == 0 lost `a sample that is no number spoils none beside it` )

    // a recording of one sample a second
    : ( Vec f ) slow ( vec_new [f] )
    = k 0
    ~ < k 200000 { ( vec_push [f] slow 0.1 ) = k + k 1 }
    : ~ Mix sm ( mix_new 1.0 )
    ( mix_wav sm @ Wav { slow 1 1 16 } 0.0 1.0 )
    ( __ok t == SOUND_RATE ( mix_len sm ) `a recording far longer than the film` )

    // ── fires ──
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {
        : ~ Scene sc ( scene_new `fire` )
        : ~ Hearth h ( hearth_fine kit sc ( v3_zero ) 1.0 5 24 )
        : b f0 ( hearth_at h sc 0.0 )
        : f w0 ( __warmth ( vec_at [Volume] . sc volumes . h volume ) )
        : b f1 ( hearth_at h sc 0.25 )
        : f w1 ( __warmth ( vec_at [Volume] . sc volumes . h volume ) )
        : b f2 ( hearth_at h sc 0.0 )
        : f w2 ( __warmth ( vec_at [Volume] . sc volumes . h volume ) )
        ( __ok t & & f0 f1 f2 `a fire burns` )
        ( __ok t & > w0 0.0 != w0 w1 `and changes` )
        ( __ok t == w0 w2 `earlier it is what it was` )
        : ~ Shower snow ( shower_new kit sc @ Falling { Snow } 500 ( v3 8.0 6.0 8.0 ) ( v3 1.0 0.0 0.0 ) )
        : b s1 ( shower_at snow sc ( v3 100.0 0.0 0.0 ) 1.0 )
        : Scatter c ( vec_at [Scatter] . sc scatters . snow crowd )
        : ~ b inside == ( scatter_len c ) 500
        = k 0
        ~ < k ( scatter_len c ) { ? > ( float_abs - . . ( scatter_at c k ) t x 100.0 ) 4.01 { = inside F } {} = k + k 1 }
        ( __ok t & s1 inside `snow goes along with the eye` )
        ( __flown t kit )
    } { ( nurl_println `skip fires and packed worlds: no device` ) }
    ( nurl_println ? == . t bad 0 `world3d: all passed` `world3d: FAILURES` )
    ^ ? == . t bad 0 0 1
}
