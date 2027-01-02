// tests/check.nu — what must hold of every world, on a small one.
$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `src/worldgen.nu`
$ `src/places.nu`
$ `src/road.nu`
$ `src/given.nu`
$ `src/boulders.nu`

: ~ i g_bad 0

@ check b ok s what → v {
    ( nurl_print ? ok `ok   ` `FAIL ` ) ( nurl_println what )
    ? ok {} { = g_bad + g_bad 1 }
}

@ finite ( Vec f32 ) v → b {
    ~ x v { : f y # f x ? ! & > y -1.0e6 < y 1.0e6 { ^ F } {} }
    ^ T
}

@ same ( Vec f32 ) a ( Vec f32 ) b → b {
    ? != ( vec_len [f32] a ) ( vec_len [f32] b ) { ^ F } {}
    : ~ i k 0
    ~ < k ( vec_len [f32] a ) { ? != # f ( vec_at [f32] a k ) # f ( vec_at [f32] b k ) { ^ F } {} = k + k 1 }
    ^ T
}

@ triangles Mesh m → i { : ~ i n 0 ~ p . m parts { = n + n ( part_triangles p ) } ^ n }

@ whole Mesh m → b {
    ~ p . m parts {
        ? | ! ( finite . p pos ) ! ( finite . p nrm ) { ^ F } {}
        ? != ( vec_len [f32] . p nrm ) ( vec_len [f32] . p pos ) { ^ F } {}
        : i n ( part_vertices p )
        ~ x . p idx { ? >= # i x n { ^ F } {} }
    }
    ^ T
}

@ water_checks World w → v {
    : i n . . w plan n
    ( check & & & ( finite . w land ) ( finite . w water ) ( finite . w moist ) ( finite . w near ) `every number is one` )
    : Lines l . w rivers
    : ~ b falls T
    : ~ i k 1
    ~ < k ( lines_len l ) {
        ? & == ( vec_at [i] . l line k ) ( vec_at [i] . l line - k 1 ) > ( line_get l k 1 ) + ( line_get l - k 1 1 ) 0.001 { = falls F } {}
        = k + k 1
    }
    ( check & falls > ( lines_len l ) 50 `no river runs uphill` )
    // (where a river enters or leaves, the surface is the river's)
    : ( Vec i ) at ( vec_zeroed [i] ( vec_len [f] . w lake_levels ) )
    : ( Vec i ) level ( vec_zeroed [i] ( vec_len [f] . w lake_levels ) )
    = k 0
    ~ < k * n n {
        : i id # i ( vec_at [i32] . w lake k )
        ? > id 0 {
            ( vec_put [i] at id + 1 ( vec_at [i] at id ) )
            ? < ( float_abs - # f ( vec_at [f32] . w water k ) ( vec_at [f] . w lake_levels id ) ) 0.01 { ( vec_put [i] level id + 1 ( vec_at [i] level id ) ) } {}
        } {}
        = k + k 1
    }
    : ~ i lakes 0
    : ~ i good 0
    = k 1
    ~ < k ( vec_len [i] at ) {
        ? > ( vec_at [i] at k ) 0 { = lakes + lakes 1 ? >= * 100 ( vec_at [i] level k ) * 97 ( vec_at [i] at k ) { = good + good 1 } {} } {}
        = k + k 1
    }
    ( check & > lakes 0 == good lakes `lakes are level` )
}

@ stand_checks GpuKit kit World w → v {
    : ( Vec V3 ) way ( vec_new [V3] )
    ( vec_push [V3] way ( v3 0.0 0.0 0.0 ) )
    : Soil so ( soil_new kit w way )
    : Stands t ( stand_trees kit w so )
    : i n ( stands_len t )
    ( check > n 1000 `there is a forest` )
    : ~ b dry T
    : f size . . w plan size
    : f gap * 2.0 TREE_GAP
    : i side + 1 # i / size gap
    : ( Vec i ) head ( vec_zeroed [i] * side side )
    : ( Vec i ) next ( vec_zeroed [i] n )
    : ~ b apart T
    : ~ i k 0
    ~ < k n {
        : f x ( stand_num t k 0 )
        : f z ( stand_num t k 1 )
        ? > ( world_depth w x z ) 0.0 { = dry F } {}
        : i cx # i / + x * 0.5 size gap
        : i cz # i / + z * 0.5 size gap
        : ~ i j 0
        ~ < j 9 {
            : i a + cx - % j 3 1
            : i b + cz - / j 3 1
            ? & & & >= a 0 >= b 0 < a side < b side {
                : ~ i o - ( vec_at [i] head + * b side a ) 1
                ~ >= o 0 {
                    ? < ( float_hypot - x ( stand_num t o 0 ) - z ( stand_num t o 1 ) ) - ( tree_room ( stand_num t k 3 ) ( stand_num t o 3 ) ) 0.01 { = apart F } {}
                    = o - ( vec_at [i] next o ) 1
                }
            } {}
            = j + j 1
        }
        ( vec_put [i] next k ( vec_at [i] head + * cz side cx ) )
        ( vec_put [i] head + * cz side cx + k 1 )
        = k + k 1
    }
    ( check dry `no tree stands in the water` )
    ( check apart `trees keep their distance` )
    : Stands again ( stand_trees kit w so )
    ( check ( same . t v . again v ) `the same trees again` )
}

@ plant_checks → v {
    : ~ Scene sc ( scene_new `plants` )
    : ~ b fits T
    : ~ b sound T
    : ~ i s 0
    ~ < s 3 {
        : Species sp ? == s 0 @ Species { Spruce } ? == s 1 @ Species { Pine } @ Species { Birch }
        : TreeMats tm ( tree_materials sc sp 0.0 1 )
        : Growth g ( growth_new sp 16.0 5 )
        : Mesh a ( trunk_mesh g tm 5 )
        : Mesh b ( tree_mesh g tm 1 5 )
        : Mesh c ( tree_mesh g tm 2 5 )
        ? | | > ( triangles a ) 300000 > ( triangles b ) 120000 > ( triangles c ) 30000 { = fits F } {}
        ? | | < ( triangles b ) 5000 < ( triangles c ) 500 <= ( triangles b ) ( triangles c ) { = fits F } {}
        ? & & ( whole a ) ( whole b ) ( whole c ) {} { = sound F }
        : i first ( limb_meshes sc sp tm 5 )
        ~ lb . g limbs { ? >= + first . lb kind ( vec_len [Mesh] . sc meshes ) { = sound F } {} }
        = s + s 1
    }
    ~ m . sc meshes { ? ( whole m ) {} { = sound F } }
    ( check fits `each level of a tree has the triangles it may have` )
    ( check sound `plants are whole` )
    ( check == 0 ( string_len ( scene_problem sc ) ) `their scene is in order` )
}

@ path_checks World w → v {
    : ( Vec V3 ) marks ( vec_new [V3] )
    ( vec_push [V3] marks ( v3 -700.0 0.0 -500.0 ) ) ( vec_push [V3] marks ( v3 0.0 0.0 200.0 ) ) ( vec_push [V3] marks ( v3 600.0 0.0 -300.0 ) )
    : ( Vec V3 ) way ( world_path w marks 3.0 40.0 )
    : ~ b over T
    : ~ b even T
    : ~ i k 0
    ~ < k ( vec_len [V3] way ) {
        : V3 q ( vec_at [V3] way k )
        ? < . q y + 2.99 ( world_surface w . q x . q z ) { = over F } {}
        ? & > k 0 > ( v3_dist q ( vec_at [V3] way - k 1 ) ) 6.0 { = even F } {}
        = k + k 1
    }
    ( check & > ( vec_len [V3] way ) 500 over `a camera's way stays above land and water` )
    ( check even `and has no jumps` )
    : ( Vec V3 ) up ( world_river_marks w ( v3_zero ) 300.0 )
    ( check > ( vec_len [V3] ( world_path w up 2.0 20.0 ) ) 100 `a camera can follow a river` )
    : ~ Flock f ( flock_new 3 30 ( v3 0.0 + 60.0 ( world_surface w 0.0 0.0 ) 0.0 ) )
    = k 0
    ~ < k 400 { ( flock_step f w 0.05 ) = k + k 1 }
    : ~ b flies T
    ~ b . f birds { ? | ! ( v3_is_finite . b at ) < . . b at y ( world_surface w . . b at x . . b at z ) { = flies F } {} ? > ( v3_dist . b at . f home ) 900.0 { = flies F } {} }
    ( check flies `a flock stays together, in the air` )
}

// The deepest water between two points, looked at every half a metre.
@ deepest_between World w V3 a V3 b2 → f {
    : i n + 1 # i * 2.0 ( v3_dist a b2 )
    : ~ f deep 0.0
    : ~ i k 0
    ~ <= k n { : V3 q ( v3_lerp a b2 / # f k # f n ) = deep ( f_max deep ( world_depth w . q x . q z ) ) = k + k 1 }
    ^ deep
}

// A ridge a step wide with a sharp bend in it, and five metres of water on both sides: the path
// keeps to it round the corner, where a curve through the same points would cut into the water.
@ bend_checks GpuKit kit Plan p0 → v {
    : ~ Plan p p0
    = . p n 512
    // (so that the world's places are four metres apart, and a row of them runs along the ridge)
    = . p size 2044.0
    : World w ( world_new kit p )
    : i n 512
    : ~ i k 0
    ~ < k * n n {
        : f x - * 4.0 # f % k n 1022.0
        : f z - * 4.0 # f / k n 1022.0
        : b ridge | & & < ( float_abs - z 10.0 ) 2.0 > x -402.0 < x 12.0 & & < ( float_abs - x 10.0 ) 2.0 > z 8.0 < z 402.0
        ( vec_put [f32] . w land k # f32 ? ridge 5.2 0.0 )
        ( vec_put [f32] . w water k # f32 5.0 )
        ( vec_put [f32] . w near k # f32 ? ridge 4.0 0.0 )
        ( vec_put [f32] . w moist k # f32 0.3 )
        = k + k 1
    }
    : ( Vec V3 ) way ( path_between w ( v3 -390.0 0.0 10.0 ) ( v3 10.0 0.0 390.0 ) )
    : ~ f deep 0.0
    = k 1
    ~ < k ( vec_len [V3] way ) { = deep ( f_max deep ( deepest_between w ( vec_at [V3] way - k 1 ) ( vec_at [V3] way k ) ) ) = k + k 1 }
    ( check & > ( vec_len [V3] way ) 20 < deep 0.71 `a path goes round a sharp bend between two waters` )
    ( check == 0 ( vec_len [V3] ( path_between w ( v3 -390.0 0.0 10.0 ) ( v3 300.0 0.0 -300.0 ) ) ) `and there is none to a place in deep water` )
    // from beside the ridge, in deep water, there is none either, near as it is
    ( check & == 0 ( vec_len [V3] ( path_between w ( v3 -390.0 0.0 16.5 ) ( v3 10.0 0.0 390.0 ) ) ) == 0 ( vec_len [V3] ( path_between w ( v3 -390.0 0.0 11.5 ) ( v3 10.0 0.0 390.0 ) ) ) `nor from one, be it a step from the ridge` )
}

// Huts stand dry and apart, and every path can be walked from one end to the other.
@ people_checks World w → v {
    : Places s ( places_of w 4.0 )
    : ~ i homes 0
    : ~ b dry T
    ~ a . s at {
        ?? . a kind { OldBoat → {} _ → { = homes + homes 1 ? > ( world_depth w . a x . a z ) 0.0 { = dry F } {} } }
    }
    ( check & > homes 1 dry `huts and lean-tos stand on dry land` )
    : ~ b whole T
    : ~ b fords T
    ~ way . s paths {
        : ~ i k 1
        ~ < k ( vec_len [V3] way ) {
            : V3 q ( vec_at [V3] way k )
            ? > ( v3_dist q ( vec_at [V3] way - k 1 ) ) 12.0 { = whole F } {}
            ? > ( deepest_between w ( vec_at [V3] way - k 1 ) q ) 1.0 { = fords F } {}
            = k + k 1
        }
    }
    ( check & > ( vec_len [( Vec V3 )] . s paths ) 0 whole `and paths without a gap lead from one to another` )
    ( check fords `through no deep water` )
    : Places t ( places_of w 4.0 )
    ( check == ( vec_len [Homestead] . s at ) ( vec_len [Homestead] . t at ) `the same seed, the same people` )
    ( places_level w s )
    : ~ b level T
    ~ a . s at { ?? . a kind { OldBoat → {} _ → { ? > ( float_abs - ( world_height w + . a x 3.0 . a z ) ( world_height w . a x . a z ) ) 0.05 { = level F } {} } } }
    ( check level `the ground under a dwelling is level` )
}

// One road comes in over the edge, ends where one can turn, is dry and can be driven.
@ road_checks GpuKit kit → v {
    : ~ i found 0
    : ~ b inside T
    : ~ b dry T
    : ~ b flat T
    : ~ b same T
    : ~ b even T
    : ~ i seed 1
    ~ <= seed 6 {
        : ~ Plan p ( plan_new seed )
        = . p n 1024
        = . p relief + 400.0 * 140.0 # f seed
        : World w ( world_new kit p )
        : Places had ( places_of w 1.0 )
        : Road r ( road_into w had )
        : i m ( vec_len [V3] . r line )
        ? > m 1 {
            = found + found 1
            : V3 a ( vec_at [V3] . r line 0 )
            : f deep - 4096.0 ( f_max ( float_abs . . r end x ) ( float_abs . . r end z ) )
            ? & & > deep 199.0 < deep 501.0 < ( float_abs - 4096.0 ( f_max ( float_abs . a x ) ( float_abs . a z ) ) ) 0.5 {} { = inside F }
            : Road again ( road_into w had )
            ? & == m ( vec_len [V3] . again line ) < ( v3_dist . r end . again end ) 1.0e-9 {} { = same F }
            ( road_level w r )
            : ~ i k 0
            ~ < k m {
                : V3 p ( vec_at [V3] . r line k )
                ? > ( world_depth w . p x . p z ) 0.0 { = dry F } {}
                ? & > k 0 < k - m 1 {
                    : V3 q ( vec_at [V3] . r line + k 1 )
                    : V3 d ( v3_sub q p )
                    : f long ( v3_len ( v3 . d x 0.0 . d z ) )
                    ? > ( float_abs - ( world_height w . q x . q z ) ( world_height w . p x . p z ) ) * 0.13 long { = flat F } {}
                    // (two metres to the left and to the right it is as high)
                    : V3 s ( v3 / * -2.0 . d z long 0.0 / * 2.0 . d x long )
                    ? > ( float_abs - ( world_height w + . p x . s x + . p z . s z ) ( world_height w - . p x . s x - . p z . s z ) ) 0.20 { = even F } {}
                } {}
                = k + k 1
            }
            // (and along its middle every two metres, where the road comes to the place to turn on, too)
            = k 1
            ~ < k m {
                : V3 p ( vec_at [V3] . r line - k 1 )
                : V3 q ( vec_at [V3] . r line k )
                : V3 h2 ( v3_lerp p q 0.5 )
                ? > ( float_abs - ( world_height w . h2 x . h2 z ) ( world_height w . p x . p z ) ) * 0.17 ( v3_dist p h2 ) { = flat F } {}
                = k + k 1
            }
            : ~ i c 0
            ~ < c 8 { : f t * 0.7853981634 # f c ? > ( float_abs - ( world_height w + . . r end x * 11.0 ( float_cos t ) + . . r end z * 11.0 ( float_sin t ) ) . . r end y ) 0.25 { = even F } {} = c + c 1 }
        } {}
        = seed + seed 1
    }
    ( check == found 6 `every land has a road` )
    ( check inside `it comes in over the edge and ends 200 to 500 m inside` )
    ( check dry `it is dry` )
    ( check flat `nowhere steeper than a car goes up` )
    ( check even `and level from side to side, and where one turns` )
    ( check same `the same seed, the same road` )
}

// A land that is given: it is taken as it is, its lake where it was told to be, its ground as it was said to be.
@ given_checks GpuKit kit → v {
    : ~ Plan p ( plan_new 5 )
    = . p n 256
    = . p size 1024.0
    = . p trees 1000.0
    = . p snow 5000.0
    : i n . p n
    : f cell ( plan_cell p )
    : ~ ( Vec f32 ) height ( vec_new [f32] )
    : ~ ( Vec f32 ) lake ( vec_new [f32] )
    : ~ ( Vec u ) ground ( vec_new [u] )
    : ~ i k 0
    ~ < k * n n {
        : f x - * cell # f % k n 512.0
        : f z - * cell # f / k n 512.0
        // (and a cliff of fourteen metres that runs through all of it)
        : f y + + + 100.0 * 30.0 ( float_sin * 0.006 x ) * 0.02 z ? < x -40.0 14.0 0.0
        // (and a pond that goes over the edge of the land, ten metres wide)
        : b wet | < ( v3_len ( v3 + x 262.0 0.0 - z 100.0 ) ) 90.0 & < x -500.0 < ( float_abs + z 300.0 ) 6.0
        ( vec_push [f32] height # f32 ? wet 71.0 y )
        ( vec_push [f32] lake # f32 ? wet 71.0 -1.0e9 )
        ( vec_push [u] ground # u ? > x 300.0 SOIL_ROCKY ? & > x 60.0 < x 140.0 SOIL_BOGGY ? & > x 160.0 < x 240.0 SOIL_OPEN ? & > x -48.0 < x -36.0 SOIL_CLIFF SOIL_ANY )
        = k + k 1
    }
    : World w ( world_given kit p @ Given { ( mem_dup height ) ( mem_dup lake ) ( mem_dup ground ) } )
    : ~ f most 0.0
    = k 0
    ~ < k * n n { ? < # f ( vec_at [f32] lake k ) 0.0 { = most ( f_max most ( float_abs - # f ( vec_at [f32] . w land k ) # f ( vec_at [f32] height k ) ) ) } {} = k + k 1 }
    ( check < most 6.0 `a land that is given stays as it is` )
    ( check & & > ( world_depth w -262.0 100.0 ) 4.0 < ( float_abs - ( world_surface w -262.0 100.0 ) 71.0 ) 0.05 == ( world_depth w 100.0 -200.0 ) 0.0 `its lake is where it was told to be, and has a bed` )
    // (all round the lake there is land above its water, and the water goes on level under that)
    : ~ b rim T
    = k 0
    ~ < k 360 {
        : f a * 0.01745329252 # f k
        : ~ f r0 60.0
        ~ & < r0 130.0 > ( world_depth w - * r0 ( float_cos a ) 262.0 + 100.0 * r0 ( float_sin a ) ) 0.0 { = r0 + r0 1.0 }
        : f x - * + r0 3.0 ( float_cos a ) 262.0
        : f z + 100.0 * + r0 3.0 ( float_sin a )
        ? | | > r0 125.0 < ( world_height w x z ) 71.0 > ( world_depth w x z ) 0.0 { = rim F } {}
        = k + k 1
    }
    ( check rim `a lake ends where land comes out of it, all round` )
    ( check < ( world_depth w -511.0 -300.0 ) 2.5 `a pond at the edge of the land is no deeper than one inside it` )
    : i row * n 60
    : i rock + row # i / + 400.0 512.0 cell
    ( check & & > ( world_wetness w 100.0 -200.0 ) 0.8 < ( world_wetness w 400.0 -200.0 ) 0.4 > # i ( vec_at [u] . w kinds * 4 rock ) 60 `mires are wet, rock is bare and dry` )
    ( check == ( lines_len . w rivers ) 0 `and no river is made up` )
    : i face + row # i / - 512.0 41.0 cell
    ( check & == # i ( vec_at [u] . w kinds * 4 face ) 255 < # i ( vec_at [u] . w kinds * 4 rock ) 245 `a cliff is rock and nothing else, and other rock is not` )
    // where there is no road, no ground is made even; and where there is one, no stone lies on it, be its points far apart
    : f middle ( world_height w 0.0 0.0 )
    ( road_level w @ Road { ( vec_new [V3] ) 4.0 ( v3_zero ) 12.0 } )
    ( check == middle ( world_height w 0.0 0.0 ) `a road that was not found leaves the land as it is` )
    : ~ ( Vec V3 ) ends ( vec_new [V3] )
    ( vec_push [V3] ends ( v3 400.0 0.0 -300.0 ) ) ( vec_push [V3] ends ( v3 400.0 0.0 300.0 ) )
    : ~ ( Vec Road ) straight ( vec_new [Road] )
    ( vec_push [Road] straight @ Road { ends 4.0 ( v3_zero ) 0.0 } )
    : ~ ( Vec Boulder ) beside ( vec_new [Boulder] )
    = k 0
    ~ < k 60 { ( boulder_alone beside w ( places_of w 0.0 ) straight + 385.0 * 0.5 # f k * 2.0 # f k k ) = k + k 1 }
    : ~ f nearest 1.0e9
    ~ b2 beside { = nearest ( f_min nearest ( float_abs - . b2 x 400.0 ) ) }
    ( check & > ( vec_len [Boulder] beside ) 5 > nearest 4.0 `no stone lies on a road, however far its points are apart` )
    // two roads that were laid at heights of their own meet at one
    : ~ ( Vec Road ) two ( vec_new [Road] )
    : ~ ( Vec V3 ) upper ( vec_new [V3] )
    : ~ ( Vec V3 ) lower ( vec_new [V3] )
    = k 0
    ~ < k 21 { ( vec_push [V3] upper ( v3 - * 10.0 # f k 100.0 130.0 50.0 ) ) ? > k 9 { ( vec_push [V3] lower ( v3 0.0 124.0 + 50.0 * 10.0 # f - k 10 ) ) } {} = k + k 1 }
    ( vec_push [Road] two @ Road { upper 4.0 ( v3_zero ) 0.0 } )
    ( vec_push [Road] two @ Road { lower 4.0 ( v3_zero ) 0.0 } )
    ( roads_joined two )
    : ( Vec V3 ) u2 . ( vec_at [Road] two 0 ) line
    : ( Vec V3 ) l2 . ( vec_at [Road] two 1 ) line
    : ~ f steepest 0.0
    = k 1
    ~ < k ( vec_len [V3] u2 ) { = steepest ( f_max steepest ( float_abs - . ( vec_at [V3] u2 k ) y . ( vec_at [V3] u2 - k 1 ) y ) ) = k + k 1 }
    = k 1
    ~ < k ( vec_len [V3] l2 ) { = steepest ( f_max steepest ( float_abs - . ( vec_at [V3] l2 k ) y . ( vec_at [V3] l2 - k 1 ) y ) ) = k + k 1 }
    ( check & & < ( float_abs - . ( vec_at [V3] u2 10 ) y . ( vec_at [V3] l2 0 ) y ) 0.001 < steepest 1.3 & == . ( vec_at [V3] u2 0 ) y 130.0 == . ( vec_at [V3] l2 10 ) y 124.0 `two roads meet at one height, and come to it little by little` )
    // what fell off the cliff lies at its foot
    : Places nobody ( places_of w 0.0 )
    : ( Vec Road ) no_roads ( vec_new [Road] )
    : ~ ( Vec Boulder ) fell ( vec_new [Boulder] )
    ( boulders_fallen fell w nobody no_roads 12 )
    : ~ i near 0
    ~ b2 fell { ? < ( float_abs + . b2 x 40.0 ) 34.0 { = near + near 1 } {} }
    ( check & > ( vec_len [Boulder] fell ) 60 > * 10 near * 9 ( vec_len [Boulder] fell ) `stones have fallen off it, and lie under it` )
    // a road cut through a ridge, with its points twenty metres apart: dry, and as steep as it says between them, too
    : ~ ( Vec V3 ) way ( vec_new [V3] )
    = k 0
    ~ < k 20 { ( vec_push [V3] way ( v3 200.0 0.0 - * 20.0 # f k 200.0 ) ) = k + k 1 }
    : i across + * n 128 # i / + 200.0 512.0 cell
    = k 0
    ~ < k n { : i q + * k n % across n : f z - * cell # f k 512.0 ? < ( float_abs z ) 14.0 { : ~ i d -3 ~ <= d 3 { ( vec_put [f32] . w land + q d # f32 + # f ( vec_at [f32] . w land + q d ) 16.0 ) ( vec_put [f32] . w water + q d # f32 - # f ( vec_at [f32] . w land + q d ) 4.0 ) = d + d 1 } } {} = k + k 1 }
    : Road r ( road_along w way 3.4 )
    ( road_level w r )
    : ~ f deepest 0.0
    : ~ f off 0.0
    = k 0
    ~ < k 180 { : f z - * 2.0 # f k 190.0 = deepest ( f_max deepest ( world_depth w 200.0 z ) ) = off ( f_max off ( float_abs - ( world_height w 200.0 z ) ( __road_height r z ) ) ) = k + k 1 }
    ( check & == deepest 0.0 < off 0.35 `a road through a ridge is dry, and lies as high as it was laid between its points, too` )
}

// A steep hillside that no map calls a cliff is not one: however much rock shows there, a little soil is left.
@ steep_checks GpuKit kit → v {
    : ~ Plan p ( plan_new 6 )
    = . p n 256
    = . p size 512.0
    = . p trees 1000.0
    = . p snow 5000.0
    : ~ ( Vec f32 ) height ( vec_new [f32] )
    : ~ ( Vec f32 ) lake ( vec_new [f32] )
    : ~ ( Vec u ) ground ( vec_new [u] )
    : ~ i k 0
    ~ < k * 256 256 {
        // (up by two metres on each, sixty-three degrees, over a hundred metres)
        : f x * 2.0 # f % k 256
        ( vec_push [f32] height # f32 + 100.0 * 2.0 ( f_clamp - x 200.0 0.0 100.0 ) )
        ( vec_push [f32] lake # f32 -1.0e9 )
        ( vec_push [u] ground # u ? & > x 240.0 < x 250.0 SOIL_CLIFF SOIL_ANY )
        = k + k 1
    }
    : World w ( world_given kit p @ Given { height lake ( mem_dup ground ) } )
    : ~ i most 0
    : ~ i least 255
    = k 0
    ~ < k * 256 256 { : i r # i ( vec_at [u] . w kinds * 4 k ) ? == # i ( vec_at [u] ground k ) SOIL_CLIFF { ? < r least { = least r } {} } { ? > r most { = most r } {} } = k + k 1 }
    ( check & & == least 255 <= most 238 > most 150 `a steep hillside is rock, but for a little, and a cliff is all rock` )
}

// A tarn on a shelf high above a valley: the shelf holds it, and the valley is as deep as it was told to be.
@ tarn_checks GpuKit kit → v {
    : ~ Plan p ( plan_new 8 )
    = . p n 256
    = . p size 1024.0
    = . p trees 1000.0
    = . p snow 5000.0
    : ~ ( Vec f32 ) height ( vec_new [f32] )
    : ~ ( Vec f32 ) lake ( vec_new [f32] )
    : ~ ( Vec u ) ground ( vec_new [u] )
    : ~ i k 0
    ~ < k * 256 256 {
        : f x - * 4.0 # f % k 256 512.0
        : f z - * 4.0 # f / k 256 512.0
        : b wet < ( v3_len ( v3 + x 300.0 0.0 z ) ) 50.0
        // (the shelf ends sixty metres from the water, and a slope of one in one goes down from there)
        ( vec_push [f32] height # f32 ? wet 300.0 ( f_clamp - 303.0 + x 190.0 100.0 303.0 ) )
        ( vec_push [f32] lake # f32 ? wet 300.0 -1.0e9 )
        ( vec_push [u] ground # u SOIL_ANY )
        = k + k 1
    }
    : World w ( world_given kit p @ Given { height lake ground } )
    ( check & & < ( float_abs - ( world_height w 200.0 0.0 ) 100.0 ) 2.0 < ( float_abs - ( world_height w -100.0 0.0 ) 213.0 ) 3.0 > ( world_depth w -300.0 0.0 ) 2.0 `a valley under a high tarn is as deep as it was told to be` )
}

// Large stones lie where they can: on dry land that is not too steep, and not where people go.
@ boulder_checks GpuKit kit → v {
    : ~ Plan p ( plan_new 11 )
    = . p n 512
    = . p size 2048.0
    : World w ( world_new kit p )
    : Places had ( places_of w 1.0 )
    : ( Vec Road ) roads ( vec_new [Road] )
    : ( Vec Boulder ) all ( boulders_strewn w had roads )
    : ~ b rests T
    : ~ i large 0
    : ~ f near 1.0e9
    ~ b2 all {
        ? | > ( world_depth w . b2 x . b2 z ) 0.3 < . ( world_normal w . b2 x . b2 z ) y 0.8 { = rests F } {}
        ? > . b2 size 2.0 { = large + large 1 } {}
        ~ a . had at { = near ( f_min near - ( float_sqrt + * - . a x . b2 x - . a x . b2 x * - . a z . b2 z - . a z . b2 z ) * 0.5 . b2 size ) }
    }
    ( check & & rests > large 8 > near 6.0 `large stones lie on dry land that holds them, and in nobody's way` )
    : ( Vec Boulder ) again ( boulders_strewn w had roads )
    : ~ b same == ( vec_len [Boulder] all ) ( vec_len [Boulder] again )
    : ~ i k 0
    ~ & same < k ( vec_len [Boulder] all ) { : Boulder a ( vec_at [Boulder] all k ) : Boulder c ( vec_at [Boulder] again k ) ? | != . a x . c x != . a size . c size { = same F } {} = k + k 1 }
    ( check same `the same seed, the same stones` )
}

// How high a road that runs along z was laid.
@ __road_height Road r f z → f {
    : ~ i k 1
    ~ & < k - ( vec_len [V3] . r line ) 1 < . ( vec_at [V3] . r line k ) z z { = k + k 1 }
    : V3 a ( vec_at [V3] . r line - k 1 )
    : V3 b2 ( vec_at [V3] . r line k )
    ^ ( f_lerp . a y . b2 y ( f_clamp / - z . a z - . b2 z . a z 0.0 1.0 ) )
}

// Mires: level, wet, dry enough to stand on, and no water has moved for them.
@ mire_checks GpuKit kit Plan p0 World dry → v {
    : ~ Plan p p0
    = . p mires 1.0
    : World w ( world_new kit p )
    : i n . p n
    : ~ i peat 0
    : ~ i wet 0
    : ~ i level 0
    : ~ i higher 0
    : ~ i k + n 1
    ~ < k - * n n + n 1 {
        : f y # f ( vec_at [f32] . w land k )
        : f o # f ( vec_at [f32] . w water k )
        ? & > y + o 0.01 < y + o 0.45 {
            = peat + peat 1
            ? > # f ( vec_at [f32] . w moist k ) 0.6 { = wet + wet 1 } {}
            ? < ( float_abs - # f ( vec_at [f32] . w land + k 1 ) y ) 0.5 { = level + level 1 } {}
        } {}
        ? > o + # f ( vec_at [f32] . dry water k ) 0.05 { ? > o y { ? <= # f ( vec_at [f32] . dry water k ) # f ( vec_at [f32] . dry land k ) { = higher + higher 1 } {} } {} } {}
        = k + k 1
    }
    // along each river, where it is open water
    : Lines l . w rivers
    : ~ f last 1.0e9
    : ~ i rises 0
    = k 0
    ~ < k ( lines_len l ) {
        ? & > k 0 == ( vec_at [i] . l line k ) ( vec_at [i] . l line - k 1 ) {} { = last 1.0e9 }
        : i q + * # i ( f_clamp + 0.5 ( line_get l k 2 ) 0.0 # f - n 1 ) n # i ( f_clamp + 0.5 ( line_get l k 0 ) 0.0 # f - n 1 )
        : f o # f ( vec_at [f32] . w water q )
        ? > o # f ( vec_at [f32] . w land q ) { ? > o + last 0.03 { = rises + rises 1 } {} = last ( f_min last o ) } {}
        = k + k 1
    }
    ( check == rises 0 `no river runs uphill through a mire` )
    : f all # f * n n
    ( check > / # f peat all 0.01 `a hundredth of the land and more is mire` )
    // (the shores of other waters are counted with them)
    ( check & > * 10 wet * 8 peat > * 10 level * 8 peat `mires are wet and level` )
    ( check < / # f higher all 0.01 `and hardly anything but their pools is flooded for them` )
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `no device` ) ^ 1 }
    : ~ Plan p ( plan_new 4 )
    = . p n 1024
    = . p size 4096.0
    = . p relief 520.0
    : World w ( world_new kit p )
    ( water_checks w )
    : World v ( world_new kit p )
    ( check & & ( same . w land . v land ) ( same . w water . v water ) ( same . w moist . v moist ) `the same seed, the same world` )
    ( stand_checks kit w )
    ( mire_checks kit p w )
    ( people_checks w )
    ( road_checks kit )
    ( given_checks kit )
    ( boulder_checks kit )
    ( steep_checks kit )
    ( tarn_checks kit )
    ( bend_checks kit p )
    // places far apart: the ground under a house is level all the same
    : ~ Plan coarse p
    = . coarse n 512
    = . coarse size 8192.0
    ( people_checks ( world_new kit coarse ) )
    ( path_checks w )
    ( plant_checks )
    : Part short ( log_part_in 1 0.5 0.16 8 1.0 )
    : ~ f sum 0.0
    ~ x . short pos { = sum + sum # f x }
    // (one of eight sides has ten triangles more than one of three)
    : Part none ( log_part_in 1 0.5 0.16 3 1.0 )
    ( check & == sum sum == - ( part_triangles short ) ( part_triangles none ) 10 `a short log has a round trunk, too` )
    // land as flat as land can be: every way out of it rises above its highest place
    : Flow flat ( flow_of ( vec_zeroed [f32] 262144 ) 512 2.0 3 0.5 )
    : ~ i out 0
    ~ d . flat down { ? < d # i32 0 { = out + out 1 } {} }
    ( check == out 2044 `level land drains over its edge` )
    ^ g_bad
}
