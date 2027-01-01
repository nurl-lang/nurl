// tests/check.nu — what must hold of every world, on a small one.
$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `src/worldgen.nu`
$ `src/places.nu`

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
