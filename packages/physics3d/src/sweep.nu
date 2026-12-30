// physics3d/sweep.nu — bodies that move further in a step than they are thick.
//
// Contacts are looked for where bodies are, so one that is on this side of a wall
// now and behind it a step later would never meet it. Such a body is moved again,
// from where it was, by as much as is sure to be free, until it is at something
// or at its goal.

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

// What is swept: where it starts and ends, in the world, and how far its furthest
// point goes at most by turning.
: Way { V3 p0 V3 p1 Quat q0 Quat q1 f turn }

// How far along the way b gets (0 … 1) before its core is within `stop` of a's;
// -1 where it is there from the start. What is further than `most` does not
// matter: 1.
@ way_free Cvx a Placing at Cvx b V3 home Quat own Way w f stop f most Work work → f {
    : Rot ra ( rot_of . at q )
    : V3 move ( v3_sub . w p1 . w p0 )
    : ~ f t 0.0
    : ~ V3 guess ( v3_zero )
    : f tol + 1.0e-5 * 0.02 stop
    : ~ i k 0
    ~ < k 40 {
        : Quat q ( quat_mid . w q0 . w q1 t )
        : V3 p ( v3_add ( v3_mad . w p0 move t ) ( quat_turned q home ) )
        : Rot r ( rot_tmul_rot ra ( rot_of ( quat_mul q own ) ) )
        : Gap g ( gap_between a b ( rot_tmul ra ( v3_sub p . at p ) ) r guess 1.0e30 work )
        ? != . g state 1 { ^ ? == k 0 -1.0 t } {}
        : f d - . g dist stop
        ? <= d tol { ^ ? == k 0 -1.0 t } {}
        = guess . g n
        : f v + . w turn ( f_max 0.0 - 0.0 ( v3_dot move ( rot_mul ra . g n ) ) )
        ? <= v 0.0 { ^ 1.0 } {}
        = t + t / d v
        ? >= t most { ^ 1.0 } {}
        = k + k 1
    }
    ^ t
}

@ __sweep_at Core c Cvx a Placing at i s i id Way w f most Work work → f {
    : Cvx b ( cvx_at c s )
    : ( Slice f ) sn ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    : f inner ( slice_at [f] sn N_INNER )
    ? == . a kind K_TRIANGLE {
        // from behind it does not count
        : V3 side ( v3_sub . w p0 ( v3_add . at p ( quat_turned . at q . a a ) ) )
        ? & == 0 & . a edges 8 < ( v3_dot side ( quat_turned . at q . a n ) ) 0.0 { ^ 1.0 } {}
    } {}
    : f dip ( f_min 0.01 * 0.25 inner )
    : f stop ( f_max 1.0e-4 ( f_max * 0.2 + . a m . b m - + . a r . b r dip ) )
    : f t ( way_free a at b ( get3 sn N_AT ) ( get4 sn N_TURN ) w stop most work )
    ? >= t 0.0 { ^ t } {}
    // at it from the start: only its middle is kept from going through
    : f r * 0.25 ( _q c id Q_INNER )
    : ~ Cvx o b
    = . o kind K_BALL
    = . o r r
    = . o m 0.0
    = . o slack 0.0
    : f u ( way_free a at o ( v3_zero ) ( quat_one ) @ Way { . w p0 . w p1 . w q0 . w q1 0.0 } + . a r r most work )
    ^ ? < u 0.0 1.0 u
}

// How far body id gets from where it was to where it is now.
@ sweep_body Core c i id Placing from Work work → f {
    : Placing to @ Placing { ( _mid c id ) ( _turn c id ) }
    : f outer ( f_min 1.0e3 ( _q c id Q_OUTER ) )
    : f inner ( _q c id Q_INNER )
    : V3 move ( v3_sub . to p . from p )
    : f far ( v3_len move )
    // (the chord of the turn, times a little for its arc)
    : f half ( float_sqrt ( f_max 0.0 - 1.0 * ( quat_dot . from q . to q ) ( quat_dot . from q . to q ) ) )
    : Way w @ Way { . from p . to p . from q . to q * * 3.2 half outer }
    // what moves itself counts for what is marked, or is very fast
    : b all | != 0 & BULLET ( _bi c id B_FLAGS ) > far * 4.0 inner
    : ~ f best 1.0
    : ~ i s ( _bi c id B_SHAPE )
    ~ >= s 0 {
        ? == 0 & SENSOR ( _si c s S_FLAGS ) {
            : Box3 b ( box3_join ( shape_box3 c s . from p . from q ) ( shape_box3 c s . to p . to q ) )
            ( vec_clear [i] . work found )
            ( tree_meets ( vec_at [Tree] . c trees 0 ) b . work found . work stack )
            ? all {
                ( tree_meets ( vec_at [Tree] . c trees 1 ) b . work found . work stack )
                ( tree_meets ( vec_at [Tree] . c trees 2 ) b . work found . work stack )
            } {}
            : i n ( vec_len [i] . work found )
            : ~ i k 0
            ~ < k n {
                : i o ( vec_at [i] . work found k )
                = k + k 1
                ? | != 0 & SENSOR ( _si c o S_FLAGS ) ! ( may_touch c s o ) { continue } {}
                : Placing at ( shape_now c o )
                ? >= ( _si c o S_KIND ) K_MESH {
                    : i g ( _si c o S_GEO )
                    ( geo_near . c geo g ( box_seen_from b at ) . work found . work stack )
                    : ~ i j n
                    ~ < j ( vec_len [i] . work found ) {
                        = best ( f_min best ( __sweep_at c ( cvx_triangle . c geo ( geo_triangle . c geo g ( vec_at [i] . work found j ) ) ) at s id w best work ) )
                        = j + j 1
                    }
                    : b _t ( vec_truncate [i] . work found n )
                } { = best ( f_min best ( __sweep_at c ( cvx_at c o ) at s id w best work ) ) }
            }
        } {}
        = s ( _si c s S_NEXT )
    }
    ^ best
}
