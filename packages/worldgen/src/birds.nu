// worldgen/birds.nu — a flock in the air: each bird keeps with its neighbours, off them
// and off the land (Reynolds 1987).
//
//   : ~ Flock f ( flock_new 3 60 ( v3 0.0 180.0 0.0 ) )
//   ( flock_into sc f )                  a node for every bird
//   ( flock_step f w 0.04 )              0.04 s later
//   ( flock_pose sc f )                  the nodes where the birds are now

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/flora/src/sprig.nu`
$ `world.nu`

: Bird { V3 at V3 go f beat f pace }

// `home`: what the flock circles about; `node0`, `mesh0`: its first node and its first
// wing beat in the scene, -1 before it is there.
: Flock { ( Vec Bird ) birds V3 home i node0 i mesh0 f time }

: i WING_BEATS 12

@ flock_new i seed i n V3 home → Flock {
    : ~ Luck l ( luck_new + seed 9100 )
    : ( Vec Bird ) b ( vec_new [Bird] )
    : V3 go @ V3 { ( luck l -1.0 1.0 ) 0.0 ( luck l -1.0 1.0 ) }
    : ~ i k 0
    ~ < k n {
        ( vec_push [Bird] b @ Bird {
            ( v3_add home ( v3 ( luck l -14.0 14.0 ) ( luck l -4.0 4.0 ) ( luck l -14.0 14.0 ) ) )
            ( v3_scale ( v3_unit ( v3_add go ( v3 ( luck l -0.2 0.2 ) 0.0 ( luck l -0.2 0.2 ) ) ) ) 12.0 )
            ( luck l 0.0 1.0 ) ( luck l 2.6 3.4 )
        } )
        = k + k 1
    }
    ^ @ Flock { b home -1 -1 0.0 }
}

// All birds `dt` seconds on. The land and the water below push them up.
@ flock_step inout Flock f World w f dt → v {
    : ( Vec Bird ) was ( vec_clone [Bird] . f birds )
    : i n ( vec_len [Bird] was )
    : ~ i k 0
    ~ < k n {
        : Bird me ( vec_at [Bird] was k )
        : ~ V3 mid ( v3_zero )
        : ~ V3 way ( v3_zero )
        : ~ V3 off ( v3_zero )
        : ~ f count 0.0
        : ~ i j 0
        ~ < j n {
            ? != j k {
                : Bird o ( vec_at [Bird] was j )
                : V3 d ( v3_sub . o at . me at )
                : f r ( v3_len d )
                ? < r 22.0 {
                    = mid ( v3_add mid d )
                    = way ( v3_add way ( v3_sub . o go . me go ) )
                    ? < r 3.2 { = off ( v3_mad off d - 0.0 / 1.0 ( f_max 0.05 * r r ) ) } {}
                    = count + count 1.0
                } {}
            } {}
            = j + j 1
        }
        : ~ V3 a ( v3_scale off 9.0 )
        ? > count 0.0 { = a ( v3_add a ( v3_add ( v3_scale mid / 0.35 count ) ( v3_scale way / 0.9 count ) ) ) } {}
        // round about home, not straight to it
        : V3 h ( v3_sub . f home . me at )
        : f far_ ( float_sqrt + * . h x . h x * . h z . h z )
        : V3 round ( v3_unit_or @ V3 { . h z 0.0 - 0.0 . h x } ( v3_zero ) )
        = a ( v3_mad ( v3_mad a ( v3_unit_or h ( v3_zero ) ) * 3.0 ( f_smoothstep 40.0 160.0 far_ ) ) round 0.6 )
        = a ( v3_add a ( v3 0.0 * 0.25 ( f_clamp . h y -8.0 8.0 ) 0.0 ) )
        : f under - . . me at y ( world_surface w . . me at x . . me at z )
        = a ( v3_add a ( v3 0.0 * 0.9 ( f_max 0.0 - 30.0 under ) 0.0 ) )
        = a ( v3_add a ( v3_scale ( curl3 5 ( v3_scale . me at 0.03 ) ) 2.0 ) )
        : f al ( v3_len a )
        ? > al 14.0 { = a ( v3_scale a / 14.0 al ) } {}
        : ~ V3 go ( v3_mad . me go a dt )
        : f sp ( f_clamp ( v3_len go ) 9.0 16.0 )
        = go ( v3_scale ( v3_unit_or go ( v3 1.0 0.0 0.0 ) ) sp )
        : f climb / . go y sp
        : f beat + . me beat * dt * . me pace ( f_clamp + 1.0 * 2.0 climb 0.35 1.6 )
        ( vec_put [Bird] . f birds k @ Bird { ( v3_mad . me at go dt ) go - beat ( float_floor beat ) . me pace } )
        = k + k 1
    }
    = . f time + . f time dt
}

// A bird of about a metre's span, looking along -Z, its wings `beat` of the way (0 … 1)
// through a stroke.
@ bird_part f beat → Part {
    : ~ Part p ( shape_grid 14 10 \ f u f v → V3 {
        : f t - * 2.0 v 1.0
        : f r * 0.055 ( float_pow ( f_max 0.0 - 1.0 * t t ) 0.6 )
        : f a * 6.283185307179586 u
        ^ @ V3 { * r ( float_cos a ) * r ( float_sin a ) * 0.30 t }
    } )
    : f up * 0.75 ( float_sin * 6.283185307179586 beat )
    : f tip * 0.55 ( float_sin * 6.283185307179586 - beat 0.16 )
    : ~ f s -1.0
    ~ < s 2.0 {
        : i v ( part_vertices p )
        : ~ i k 0
        ~ <= k 6 {
            : f t / # f k 6.0
            : f an ? < t 0.45 up + up * 0.8 tip
            : f x0 * 0.24 ( f_min 1.0 / t 0.45 )
            : f x1 * 0.32 ( f_max 0.0 / - t 0.45 0.55 )
            : f x + 0.03 + * x0 ( float_cos up ) * x1 ( float_cos an )
            : f y + * x0 ( float_sin up ) * x1 ( float_sin an )
            : f sweep * 0.16 ( float_pow t 1.6 )
            : f chord * 0.17 - 1.06 ( float_pow t 2.4 )
            ( push3 . p pos ( v3 * s x + 0.02 y - sweep 0.09 ) ) ( push3 . p pos ( v3 * s x + 0.012 y + - sweep 0.09 chord ) )
            ? < k 6 { : i q + v * 2 k ( part_quad p q + q 1 + q 3 + q 2 ) } {}
            = k + k 1
        }
        = s + s 2.0
    }
    : i v ( part_vertices p )
    ( push3 . p pos ( v3 -0.02 0.0 0.24 ) ) ( push3 . p pos ( v3 0.02 0.0 0.24 ) ) ( push3 . p pos ( v3 0.07 0.0 0.40 ) ) ( push3 . p pos ( v3 -0.07 0.0 0.40 ) )
    ( part_quad p v + v 3 + v 2 + v 1 )
    ( vec_clear [f32] . p uv )
    ( part_make_normals p )
    ^ p
}

@ flock_into inout Scene sc inout Flock f → v {
    : i mat ( scene_material sc ( leaf_material `feathers` ( v3 0.10 0.095 0.09 ) 0.12 ( v3_all 1.0 ) 0.7 ) )
    = . f mesh0 ( vec_len [Mesh] . sc meshes )
    : ~ i k 0
    ~ < k WING_BEATS { : i _m ( scene_mesh sc ( mesh_of_part `bird` ( bird_part / # f k # f WING_BEATS ) mat ) ) = k + k 1 }
    = . f node0 ( vec_len [SceneNode] . sc nodes )
    = k 0
    ~ < k ( vec_len [Bird] . f birds ) { : i _n ( scene_put sc `bird` ( mesh_at . f mesh0 ) ( v3_zero ) ) = k + k 1 }
    ( flock_pose sc f )
}

@ flock_pose inout Scene sc Flock f → v {
    ? < . f node0 0 { ^ } {}
    : ~ i k 0
    ~ < k ( vec_len [Bird] . f birds ) {
        : Bird b ( vec_at [Bird] . f birds k )
        : ~ SceneNode n ( scene_node_new `bird` -1 ( mesh_at + . f mesh0 % # i * . b beat # f WING_BEATS WING_BEATS ) )
        = . n trs F
        = . n m ( aff_look . b at ( v3_add . b at . b go ) ( v3 0.0 1.0 0.0 ) )
        ( vec_put [SceneNode] . sc nodes + . f node0 k n )
        = k + k 1
    }
}
