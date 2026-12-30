// physics3d/sweep.nu — bodies that move further in a step than they are thick.
//
// Contacts are looked for where bodies are, so one that is on this side of a wall
// now and behind it a step later would never meet it. Such a body is moved again,
// from where it was, by as much as is sure to be free, until it is at something
// or at its goal. It turns on the way: about its centre, or about the place where
// it touches something already.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `num.nu`
$ `solid.nu`
$ `convex.nu`
$ `core.nu`
$ `batch.nu`

@ quat_mid Quat a Quat b f t → Quat {
    : f s ? < ( quat_dot a b ) 0.0 - 0.0 t t
    : f k - 1.0 t
    ^ ( quat_unit @ Quat { + * . a x k * . b x s + * . a y k * . b y s + * . a z k * . b z s + * . a w k * . b w s } )
}

// What is swept: where it starts and ends, in the world; the axis it turns about
// on the way, as long as it turns fast at most, in radians a way.
: Way { V3 p0 V3 p1 Quat q0 Quat q1 V3 spin }

@ way_of V3 p0 V3 p1 Quat q0 Quat q1 → Way {
    : ~ Quat d ( quat_mul q1 ( quat_conj q0 ) )
    ? < . d w 0.0 { = d @ Quat { - 0.0 . d x - 0.0 . d y - 0.0 . d z - 0.0 . d w } } {}
    // (`quat_mid` is fastest in the middle: four times the tangent of a quarter
    // of the angle)
    ^ @ Way { p0 p1 q0 q1 ( v3_scale @ V3 { . d x . d y . d z } / 4.0 + 1.0 . d w ) }
}

// How far the core of a shape reaches from its middle.
@ __core_reach Cvx b → f {
    : V3 h . b h
    ? == . b kind K_BOX { ^ ( v3_len h ) } {}
    ? == . b kind K_CAPSULE { ^ . h y } {}
    ? == . b kind K_CYLINDER { ^ ( float_sqrt + * . h x . h x * . h y . h y ) } {}
    ? == . b kind K_HULL {
        : ~ f most 0.0
        : ~ i k 0
        ~ < + k 2 ( slice_len [f] . b core ) { : V3 p ( get3 . b core k ) = most ( f_max most ( v3_dot p p ) ) = k + k 3 }
        ^ ( float_sqrt most )
    } {}
    ^ 0.0
}

// The most looks at one pair of shapes on one way.
: i LOOKS 256

// How far along the way b gets (0 … 1) with its core no nearer to a's than `stop`;
// -1 where it is nearer from the start. What is further than `most` does not
// matter: 1. `slip` 0: up to a hair before that. Above 0, for what turns while it
// touches: it goes on by at least so much at a time, may be that much deeper
// between two looks, and what is too near from the start may come no nearer.
@ way_free Cvx a Placing at Cvx b V3 home Quat own Way w f stop f slip f most Work work → f {
    : Rot ra ( rot_of . at q )
    : V3 move ( v3_sub . w p1 . w p0 )
    : f hair + 1.0e-6 * 1.0e-7 stop
    // what is round about its own axis is where it was when it turns about that
    : f reach ( __core_reach b )
    : f arm ( v3_len home )
    : f swing ? | == . b kind K_CAPSULE == . b kind K_CYLINDER ( v3_len ( v3_cross . w spin ( quat_turned ( quat_mul . w q0 own ) @ V3 { 0.0 1.0 0.0 } ) ) ) 1.0e300
    : ~ f least stop
    : ~ f by slip
    : ~ f was 0.0
    : ~ f t 0.0
    : ~ f bad -1.0
    : ~ V3 guess ( v3_zero )
    : ~ i k 0
    ~ < k LOOKS {
        : Quat q ( quat_mid . w q0 . w q1 t )
        : V3 p ( v3_add ( v3_mad . w p0 move t ) ( quat_turned q home ) )
        : Rot r ( rot_tmul_rot ra ( rot_of ( quat_mul q own ) ) )
        : Gap g ( gap_between a b ( rot_tmul ra ( v3_sub p . at p ) ) r guess 1.0e30 work )
        ? & & == k 0 > slip 0.0 == . g state 1 {
            = least ( f_min stop ( f_min . g dist ( f_max - . g dist slip * 0.25 stop ) ) )
            = by ( f_min slip * 0.5 least )
        } {}
        ? | != . g state 1 < . g dist least {
            ? == k 0 { ^ -1.0 } {}
            // somewhere since the last look: as near to it as a few more tell
            = bad t
        } {
            ? >= bad 0.0 { = was t } {
                : f d - . g dist least
                ? & == slip 0.0 <= d * 2.0 hair { ^ t } {}
                = guess . g n
                : V3 n ( rot_mul ra . g n )
                : f side ( v3_len ( v3_cross . w spin n ) )
                : f v + ( f_max 0.0 - 0.0 ( v3_dot move n ) ) + * arm side * reach ( f_min side swing )
                ? <= v 0.0 { ^ 1.0 } {}
                // (at its goal, and looked at there)
                ? >= t most { ^ 1.0 } {}
                = was t
                = t + t / ( f_max - d hair by ) v
                ? >= t most { ? > by - d hair { = t most } { ^ 1.0 } } {}
            }
        }
        ? >= bad 0.0 {
            ? <= - bad was * 0.02 bad { ^ was } {}
            = t * 0.5 + was bad
        } {}
        = k + k 1
    }
    ^ was
}

// Where shape s has its middle, seen from the point its body turns about.
inline @ __home ( Slice f ) sn V3 hold → V3 { ^ ( v3_sub ( get3 sn N_AT ) hold ) }

// From behind a triangle does not count.
@ __behind Cvx a Placing at V3 from → b {
    ? & == . a kind K_TRIANGLE == 0 & . a edges 8 {} { ^ F }
    ^ < ( v3_dot ( v3_sub from ( v3_add . at p ( quat_turned . at q . a a ) ) ) ( quat_turned . at q . a n ) ) 0.0
}

// How near to each other the cores of a and b may come.
inline @ __stop Cvx a Cvx b f dip → f { ^ ( f_max 1.0e-4 ( f_max * 0.2 + . a m . b m - + . a r . b r dip ) ) }

inline @ __dip f inner → f { ^ ( f_min 0.01 * 0.25 inner ) }

// What a body holds on to while it moves: a point of it, from its centre, and how
// far that is from what stands there.
: Hold { V3 at f gap }

// The nearer of `most` and where shape s of a body at `from` is nearest to a. A
// body that touches something swings about that place, not about its centre.
@ __held Core c Cvx a Placing at i s Placing from V3 spin Hold most Work work → Hold {
    ? ( __behind a at . from p ) { ^ most } {}
    : Cvx b ( cvx_at c s )
    : ( Slice f ) sn ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    : Placing own ( shape_pose c s . from p . from q )
    : Rot ra ( rot_of . at q )
    : f round + . a r . b r
    : f thin + . a m . b m
    : Gap g ( gap_between a b ( rot_tmul ra ( v3_sub . own p . at p ) ) ( rot_tmul_rot ra ( rot_of . own q ) ) ( v3_zero ) + + round thin * 2.0 ( __dip ( slice_at [f] sn N_INNER ) ) work )
    ? == . g state 1 {} { ^ most }
    : f gap - . g dist + round thin
    ? < gap . most gap {} { ^ most }
    : ~ V3 p ( quat_turned ( quat_conj . own q ) ( v3_sub ( v3_add . at p ( rot_mul ra . g pb ) ) . own p ) )
    // (what rolls about its axis takes no point of its rim along)
    ? == . b kind K_CYLINDER {
        : V3 w ( quat_turned ( quat_conj . own q ) spin )
        ? > * . w y . w y * 0.5 ( v3_dot w w ) { = p @ V3 { 0.0 . p y 0.0 } } {}
    } {}
    ^ @ Hold { ( v3_add ( get3 sn N_AT ) ( quat_turned ( get4 sn N_TURN ) p ) ) gap }
}

@ __sweep_at Core c Cvx a Placing at i s i id Placing from Way w V3 hold f most Work work → f {
    ? ( __behind a at . from p ) { ^ 1.0 } {}
    : Cvx b ( cvx_at c s )
    : ( Slice f ) sn ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    : f dip ( __dip ( slice_at [f] sn N_INNER ) )
    : f stop ( __stop a b dip )
    : f t ( way_free a at b ( __home sn hold ) ( get4 sn N_TURN ) w stop * 0.25 dip most work )
    ? >= t 0.0 { ^ t } {}
    // inside it from the start: only its middle is kept from going through
    : f r * 0.25 ( _q c id Q_INNER )
    : ~ Cvx o b
    = . o kind K_BALL
    = . o r r
    = . o m 0.0
    = . o slack 0.0
    : f u ( way_free a at o ( v3_neg hold ) ( quat_one ) w + . a r r * 0.25 dip most work )
    ^ ? < u 0.0 1.0 u
}

// How far a body gets, 0 … 1; the point of it, from its centre, that goes there in
// a straight line while the rest turns about it; and by how much its goal moved.
: Swept { f t V3 hold V3 lift }

// Where a body is a share t of its way.
@ swept_to Placing from Placing to Swept s → Placing {
    : Quat q ( quat_mid . from q . to q . s t )
    : V3 a ( v3_add . from p ( quat_turned . from q . s hold ) )
    : V3 b ( v3_add ( v3_add . to p . s lift ) ( quat_turned . to q . s hold ) )
    ^ @ Placing { ( v3_sub ( v3_lerp a b . s t ) ( quat_turned q . s hold ) ) q }
}

// How far body id gets from where it was to where it is now.
@ sweep_body Core c i id Placing from Work work → Swept {
    : Placing to @ Placing { ( _mid c id ) ( _turn c id ) }
    // what moves itself counts for what is marked, or is very fast
    : b all | != 0 & BULLET ( _bi c id B_FLAGS ) > ( v3_dist . to p . from p ) * 4.0 ( _q c id Q_INNER )
    // everything there may be on the way: shape, other shape, triangle
    ( vec_clear [i] . work ci )
    : ~ i s ( _bi c id B_SHAPE )
    ~ >= s 0 {
        ? == 0 & SENSOR ( _si c s S_FLAGS ) { ( __on_the_way c s from to all work ) } {}
        = s ( _si c s S_NEXT )
    }
    : Way free ( way_of . from p . to p . from q . to q )
    : ~ Hold hold @ Hold { ( v3_zero ) 1.0e300 }
    : i n / ( vec_len [i] . work ci ) 3
    : ~ i k 0
    ~ < k n {
        : i o ( vec_at [i] . work ci + * 3 k 1 )
        = hold ( __held c ( __part_of c o ( vec_at [i] . work ci + * 3 k 2 ) ) ( shape_now c o ) ( vec_at [i] . work ci * 3 k ) from . free spin hold work )
        = k + k 1
    }
    : V3 h . hold at
    : ~ Swept best @ Swept { ( __sweep_all c id from to h work ) h ( v3_zero ) }
    // What touches and gets nowhere is lifted out of what is in its way by the
    // little it would be too deep at its goal, or nearer to that.
    : ~ f share 1.0
    ~ & & < . best t 0.1 < . hold gap 1.0e300 > share 0.1 {
        : Placing goal ( swept_to from to @ Swept { share h ( v3_zero ) } )
        : V3 lift ( __lift c from goal work )
        ? > ( v3_dot lift lift ) 0.0 {
            : f t * share ( __sweep_all c id from @ Placing { ( v3_add . goal p lift ) . goal q } h work )
            ? > t . best t { = best @ Swept { t h ( v3_scale lift / 1.0 share ) } } {}
        } {}
        = share * 0.5 share
    }
    ^ best
}

@ __sweep_all Core c i id Placing from Placing to V3 h Work work → f {
    : Way free ( way_of . from p . to p . from q . to q )
    : Way w @ Way { ( v3_add . from p ( quat_turned . from q h ) ) ( v3_add . to p ( quat_turned . to q h ) ) . from q . to q . free spin }
    : i n / ( vec_len [i] . work ci ) 3
    : ~ f best 1.0
    : ~ i k 0
    ~ < k n {
        : i o ( vec_at [i] . work ci + * 3 k 1 )
        = best ( f_min best ( __sweep_at c ( __part_of c o ( vec_at [i] . work ci + * 3 k 2 ) ) ( shape_now c o ) ( vec_at [i] . work ci * 3 k ) id from w h best work ) )
        = k + k 1
    }
    ^ best
}

// What takes a body at `goal` out of all it would be too deep in; nothing where
// that is more than a little.
@ __lift Core c Placing from Placing goal Work work → V3 {
    : i n / ( vec_len [i] . work ci ) 3
    : ~ V3 lift ( v3_zero )
    : ~ f most 0.0
    : ~ i turn 0
    ~ < turn 3 {
        : ~ i k 0
        ~ < k n {
            : i s ( vec_at [i] . work ci * 3 k )
            : i o ( vec_at [i] . work ci + * 3 k 1 )
            : Cvx a ( __part_of c o ( vec_at [i] . work ci + * 3 k 2 ) )
            : Placing at ( shape_now c o )
            = k + k 1
            ? ( __behind a at . from p ) { continue } {}
            : Cvx b ( cvx_at c s )
            : f dip ( __dip ( _sn c s N_INNER ) )
            : f stop ( __stop a b dip )
            = most ( f_max most dip )
            : Placing own ( shape_pose c s ( v3_add . goal p lift ) . goal q )
            : Rot ra ( rot_of . at q )
            : Gap g ( gap_between a b ( rot_tmul ra ( v3_sub . own p . at p ) ) ( rot_tmul_rot ra ( rot_of . own q ) ) ( v3_zero ) stop work )
            ? == . g state 2 { ^ ( v3_zero ) } {}
            ? & == . g state 1 < . g dist stop { = lift ( v3_mad lift ( rot_mul ra . g n ) - stop . g dist ) } {}
        }
        = turn + turn 1
    }
    ^ ? < ( v3_len lift ) * 2.0 most lift ( v3_zero )
}

// Shape o, or triangle t of it.
@ __part_of Core c i o i t → Cvx {
    ^ ? < t 0 ( cvx_at c o ) ( cvx_triangle . c geo ( geo_triangle . c geo ( _si c o S_GEO ) t ) )
}

@ __on_the_way Core c i s Placing from Placing to b all Work work → v {
    // (a point it swings about may lead it further out than either end)
    : Box3 b ( box3_wide ( box3_join ( shape_box3 c s . from p . from q ) ( shape_box3 c s . to p . to q ) ) 0.01 )
    ( vec_clear [i] . work found )
    : ~ i t 0
    ~ < t ? all 3 1 { ( tree_meets ( vec_at [Tree] . c trees t ) b . work found . work stack ) = t + t 1 }
    : i n ( vec_len [i] . work found )
    : ~ i k 0
    ~ < k n {
        : i o ( vec_at [i] . work found k )
        = k + k 1
        ? | != 0 & SENSOR ( _si c o S_FLAGS ) ! ( may_touch c s o ) { continue } {}
        ? < ( _si c o S_KIND ) K_MESH {
            ( vec_push [i] . work ci s ) ( vec_push [i] . work ci o ) ( vec_push [i] . work ci -1 )
            continue
        } {}
        ( geo_near . c geo ( _si c o S_GEO ) ( box_seen_from b ( shape_now c o ) ) . work found . work stack )
        : ~ i j n
        ~ < j ( vec_len [i] . work found ) {
            ( vec_push [i] . work ci s ) ( vec_push [i] . work ci o ) ( vec_push [i] . work ci ( vec_at [i] . work found j ) )
            = j + j 1
        }
        : b _t ( vec_truncate [i] . work found n )
    }
}
