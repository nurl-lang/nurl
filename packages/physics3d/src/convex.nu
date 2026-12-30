// physics3d/convex.nu — how far apart two convex shapes are, and where they touch.
//
// A shape with sharp edges is measured by its core, the same shape a little
// smaller: two bodies that touch still have a gap between their cores, whose
// direction (GJK) is the direction they push each other in. Only where the cores
// themselves meet is the way out looked for on the inside (EPA). How deep a
// contact is comes from the whole shapes, always.
//
// Two shapes are looked at from the frame of the first: `t` and `r` say where
// the second is in it, and a normal points from the first to the second.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `num.nu`
$ `tree.nu`

: i K_BALL 0

: i K_CAPSULE 1

: i K_BOX 2

: i K_CYLINDER 3

: i K_HULL 4

: i K_TRIANGLE 5

: i K_MESH 6

: i K_FIELD 7

// `h`: half the sizes of a box; radius, half the height of a cylinder; half the
// length of a capsule in h.y. `r`: what is around it (ball, capsule). `m`: how
// much smaller the core is; `slack`: how far core and shape are apart at most.
: Cvx {
    i kind
    V3 h
    f r
    f m
    f slack
    ( Slice f ) core  // hull: the vertices of the core
    ( Slice f ) full  // …and its own
    ( Slice f ) plane  // four numbers a face
    ( Slice i ) starts
    ( Slice i ) loops
    V3 a  // triangle; a hull: its middle, which need not be where its origin is
    V3 b
    V3 c
    V3 n  // its normal
    i edges  // bit 0 … 2: edge ab, bc, ca can be hit from the side; bit 3: both sides count
}

// Room to work in: one for each thread.
: Work {
    ( Vec f ) sx  // simplex: four points of A - B, the four on A
    ( Vec f ) ev  // the polytope's corners, six numbers each
    ( Vec f ) en  // its faces: normal and distance
    ( Vec i ) ef  // …corners and whether they stand
    ( Vec i ) ee  // edges of a hole in it
    ( Vec f ) pa  // faces to be clipped: normal, then x y z and a name each
    ( Vec f ) pb
    ( Vec f ) c0
    ( Vec f ) c1
    ( Vec f ) mf  // the contact: normal, then x y z, gap and name each
    ( Vec i ) stack
    ( Vec i ) found
    ( Vec f ) num
    ( Vec f ) key  // room to sort contacts in
    ( Vec i ) ord
    ( Vec i ) ci
    ( Vec f32 ) cf
    ( Vec f ) cl
}

: i EPA_CORNERS 80

: i EPA_FACES 240

: i FACE_MOST 128

// How much deeper a contact may look along the normal of a face for it to count.
: f FLAT 0.0001

@ work_new → Work {
    ^ @ Work {
        ( vec_zeroed [f] 24 ) ( vec_zeroed [f] * 6 EPA_CORNERS ) ( vec_zeroed [f] * 4 EPA_FACES ) ( vec_zeroed [i] * 4 EPA_FACES ) ( vec_zeroed [i] * 2 EPA_FACES )
        ( vec_zeroed [f] + 4 * 4 FACE_MOST ) ( vec_zeroed [f] + 4 * 4 FACE_MOST ) ( vec_zeroed [f] * 8 + FACE_MOST 8 ) ( vec_zeroed [f] * 8 + FACE_MOST 8 ) ( vec_zeroed [f] * 10 + FACE_MOST 8 )
        ( vec_zeroed [i] TREE_STACK ) ( vec_new [i] ) ( vec_zeroed [f] 64 )
        ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f32] ) ( vec_new [f] )
    }
}

// The corner of `pts` furthest along d.
inline @ __furthest ( Slice f ) pts V3 d → V3 {
    : i n ( slice_len [f] pts )
    : ~ f best -1.0e300
    : ~ i at 0
    : ~ i k 0
    ~ <= + k 3 n {
        : ( Slice f ) w ( slice_window [f] pts k 3 )
        : f x + + * ( slice_at [f] w 0 ) . d x * ( slice_at [f] w 1 ) . d y * ( slice_at [f] w 2 ) . d z
        ? > x best { = best x = at k } {}
        = k + k 3
    }
    ^ ( get3 pts at )
}

inline @ __with_sign f x f s → f { ^ ? < s 0.0 - 0.0 x x }

// The point of the core furthest along d, in the shape's frame.
simd @ core_tip Cvx c V3 d → V3 {
    ? == . c kind K_BOX {
        ^ @ V3 { ( __with_sign - . . c h x . c m . d x ) ( __with_sign - . . c h y . c m . d y ) ( __with_sign - . . c h z . c m . d z ) }
    } {}
    ? == . c kind K_BALL { ^ ( v3_zero ) } {}
    ? == . c kind K_CAPSULE { ^ @ V3 { 0.0 ( __with_sign . . c h y . d y ) 0.0 } } {}
    ? == . c kind K_TRIANGLE {
        : f x ( v3_dot . c a d )
        : f y ( v3_dot . c b d )
        : f z ( v3_dot . c c d )
        ^ ? & >= x y >= x z . c a ? >= y z . c b . c c
    } {}
    ? == . c kind K_CYLINDER {
        : f l ( float_sqrt + * . d x . d x * . d z . d z )
        : f y ( __with_sign - . . c h y . c m . d y )
        ? > l * 1.0e-9 ( float_abs . d y ) {} { ^ @ V3 { 0.0 y 0.0 } }
        : f k / - . . c h x . c m l
        ^ @ V3 { * k . d x y * k . d z }
    } {}
    ^ ( __furthest . c core d )
}

// How far the whole shape reaches along the unit vector n from its origin.
simd @ reach_along Cvx c V3 n → f {
    ? == . c kind K_BOX { ^ + + * . . c h x ( float_abs . n x ) * . . c h y ( float_abs . n y ) * . . c h z ( float_abs . n z ) } {}
    ? == . c kind K_BALL { ^ . c r } {}
    ? == . c kind K_CAPSULE { ^ + . c r * . . c h y ( float_abs . n y ) } {}
    ? == . c kind K_CYLINDER { ^ + * . . c h x ( float_sqrt + * . n x . n x * . n z . n z ) * . . c h y ( float_abs . n y ) } {}
    ? == . c kind K_TRIANGLE { ^ ( f_max ( v3_dot . c a n ) ( f_max ( v3_dot . c b n ) ( v3_dot . c c n ) ) ) } {}
    ^ ( v3_dot n ( __furthest . c full n ) )
}

// ── the point of a triangle nearest to the origin ──

: Nearest3 { V3 p f d2 f u f v f w }

inline @ __at_corner V3 a f u f v f w → Nearest3 { ^ @ Nearest3 { a ( v3_dot a a ) u v w } }

simd @ near_edge V3 a V3 b → Nearest3 {
    : V3 ab ( v3_sub b a )
    : f l ( v3_dot ab ab )
    : f t - 0.0 ( v3_dot a ab )
    ? <= t 0.0 { ^ ( __at_corner a 1.0 0.0 0.0 ) } {}
    ? >= t l { ^ ( __at_corner b 0.0 1.0 0.0 ) } {}
    : f k / t l
    : V3 p ( v3_mad a ab k )
    ^ @ Nearest3 { p ( v3_dot p p ) - 1.0 k k 0.0 }
}

simd @ near_triangle V3 a V3 b V3 c → Nearest3 {
    : V3 ab ( v3_sub b a )
    : V3 ac ( v3_sub c a )
    : V3 n ( v3_cross ab ac )
    : f nn ( v3_dot n n )
    ? > nn * 1.0e-24 * ( v3_dot ab ab ) ( v3_dot ac ac ) {} { ^ ( __near_thin a b c ) }
    : f d1 - 0.0 ( v3_dot ab a )
    : f d2 - 0.0 ( v3_dot ac a )
    ? & <= d1 0.0 <= d2 0.0 { ^ ( __at_corner a 1.0 0.0 0.0 ) } {}
    : f d3 - 0.0 ( v3_dot ab b )
    : f d4 - 0.0 ( v3_dot ac b )
    ? & >= d3 0.0 <= d4 d3 { ^ ( __at_corner b 0.0 1.0 0.0 ) } {}
    : f vc - * d1 d4 * d3 d2
    ? & & <= vc 0.0 >= d1 0.0 <= d3 0.0 { ^ ( near_edge a b ) } {}
    : f d5 - 0.0 ( v3_dot ab c )
    : f d6 - 0.0 ( v3_dot ac c )
    ? & >= d6 0.0 <= d5 d6 { ^ ( __at_corner c 0.0 0.0 1.0 ) } {}
    : f vb - * d5 d2 * d1 d6
    ? & & <= vb 0.0 >= d2 0.0 <= d6 0.0 { : Nearest3 q ( near_edge a c ) ^ @ Nearest3 { . q p . q d2 . q u 0.0 . q v } } {}
    : f va - * d3 d6 * d5 d4
    ? & & <= va 0.0 >= - d4 d3 0.0 >= - d5 d6 0.0 { : Nearest3 q ( near_edge b c ) ^ @ Nearest3 { . q p . q d2 0.0 . q u . q v } } {}
    : f k / 1.0 + + va vb vc
    : V3 p ( v3_scale n / ( v3_dot a n ) nn )
    ^ @ Nearest3 { p ( v3_dot p p ) * va k * vb k * vc k }
}

@ __near_thin V3 a V3 b V3 c → Nearest3 {
    : Nearest3 x ( near_edge a b )
    : Nearest3 y ( near_edge b c )
    : Nearest3 z ( near_edge a c )
    ? & <= . x d2 . y d2 <= . x d2 . z d2 { ^ x } {}
    ? <= . y d2 . z d2 { ^ @ Nearest3 { . y p . y d2 0.0 . y u . y v } } {}
    ^ @ Nearest3 { . z p . z d2 . z u 0.0 . z v }
}

// ── GJK ──

// `state` 0: further apart than was asked about (`dist` or more), 1: a gap of
// `dist` between the cores, 2: the cores meet. pa, pb: the nearest points of the
// cores.
: Gap { i state f dist V3 n V3 pa V3 pb i corners }

inline @ __put_corner ( Slice f ) sx i k V3 w V3 a → v { ( set3 sx * 3 k w ) ( set3 sx + 12 * 3 k a ) }

inline @ __move_corner ( Slice f ) sx i to i from → v {
    ? == to from {} { ( __put_corner sx to ( get3 sx * 3 from ) ( get3 sx + 12 * 3 from ) ) }
}

simd @ gap_between Cvx a Cvx b V3 t Rot r V3 guess f far Work work → Gap {
    : ( Slice f ) sx ( slice_window [f] ( slice_from_vec [f] . work sx ) 0 24 )
    // v: from the nearest point of B to that of A
    : ~ V3 v ( v3_scale guess -1.0 )
    ? > ( v3_dot v v ) 0.0 {} { = v ( v3_scale t -1.0 ) }
    ? > ( v3_dot v v ) 0.0 {} { = v @ V3 { 0.0 -1.0 0.0 } }
    : ~ f vv 1.0e300
    : ~ i n 0
    : ~ i turn 0
    : ~ f u0 1.0
    : ~ f u1 0.0
    : ~ f u2 0.0
    : ~ f big 0.0
    ~ < turn 48 {
        = turn + turn 1
        : V3 pa ( core_tip a ( v3_scale v -1.0 ) )
        : V3 pb ( v3_add t ( rot_mul r ( core_tip b ( rot_tmul r v ) ) ) )
        : V3 w ( v3_sub pa pb )
        : f vw ( v3_dot v w )
        : f len2 ( v3_dot v v )
        ? & > vw 0.0 > * vw vw * * far far len2 { : f l ( float_sqrt len2 ) ^ @ Gap { 0 / vw l ( v3_scale v / -1.0 l ) pa pb 0 } } {}
        ? & > n 0 <= - vv vw * 1.0e-9 vv { break } {}
        : ~ b had F
        : ~ i k 0
        ~ < k n { ? == 0.0 ( v3_dist w ( get3 sx * 3 k ) ) { = had T } {} = k + k 1 }
        ? had { break } {}
        ( __put_corner sx n w pa )
        = n + n 1
        = big ( f_max big ( v3_dot w w ) )
        // the nearest point of what the corners span, and the corners it needs
        : ~ V3 p w
        : ~ f d2 0.0
        : ~ f nu0 1.0
        : ~ f nu1 0.0
        : ~ f nu2 0.0
        ? == n 1 { = d2 ( v3_dot w w ) } ? == n 2 {
            : Nearest3 q ( near_edge ( get3 sx 0 ) ( get3 sx 3 ) )
            = p . q p = d2 . q d2 = nu0 . q u = nu1 . q v
        } ? == n 3 {
            : Nearest3 q ( near_triangle ( get3 sx 0 ) ( get3 sx 3 ) ( get3 sx 6 ) )
            = p . q p = d2 . q d2 = nu0 . q u = nu1 . q v = nu2 . q w
        } {
            : V3 a0 ( get3 sx 0 )
            : V3 a1 ( get3 sx 3 )
            : V3 a2 ( get3 sx 6 )
            : V3 a3 ( get3 sx 9 )
            : ~ i face -1
            = d2 1.0e300
            ? ( __outside a0 a1 a2 a3 ) { : Nearest3 q ( near_triangle a0 a1 a2 ) ? < . q d2 d2 { = face 3 = p . q p = d2 . q d2 = nu0 . q u = nu1 . q v = nu2 . q w } {} } {}
            ? ( __outside a0 a1 a3 a2 ) { : Nearest3 q ( near_triangle a0 a1 a3 ) ? < . q d2 d2 { = face 2 = p . q p = d2 . q d2 = nu0 . q u = nu1 . q v = nu2 . q w } {} } {}
            ? ( __outside a0 a2 a3 a1 ) { : Nearest3 q ( near_triangle a0 a2 a3 ) ? < . q d2 d2 { = face 1 = p . q p = d2 . q d2 = nu0 . q u = nu1 . q v = nu2 . q w } {} } {}
            ? ( __outside a1 a2 a3 a0 ) { : Nearest3 q ( near_triangle a1 a2 a3 ) ? < . q d2 d2 { = face 0 = p . q p = d2 . q d2 = nu0 . q u = nu1 . q v = nu2 . q w } {} } {}
            ? < face 0 { ^ @ Gap { 2 0.0 ( v3_zero ) pa pb 4 } } {}
            ? == face 2 { ( __move_corner sx 2 3 ) } ? == face 1 { ( __move_corner sx 1 2 ) ( __move_corner sx 2 3 ) } ? == face 0 { ( __move_corner sx 0 1 ) ( __move_corner sx 1 2 ) ( __move_corner sx 2 3 ) } {}
            = n 3
        }
        // no nearer than before: this is as near as the numbers allow
        ? >= d2 vv {
            // (the corners may have moved: the weights below belong to them)
            = u0 nu0 = u1 nu1 = u2 nu2 = v p = vv d2
            break
        } {}
        = v p
        = vv d2
        // corners without weight go
        : ~ i m 0
        ? > nu0 0.0 { = u0 nu0 = m 1 } {}
        ? > nu1 0.0 { ( __move_corner sx m 1 ) ? == m 0 { = u0 nu1 } { = u1 nu1 } = m + m 1 } {}
        ? > nu2 0.0 { ( __move_corner sx m 2 ) ? == m 0 { = u0 nu2 } ? == m 1 { = u1 nu2 } { = u2 nu2 } = m + m 1 } {}
        = n m
        ? < n 3 { = u2 0.0 } {}
        ? < n 2 { = u1 0.0 } {}
        ? <= vv * 1.0e-20 big { ^ @ Gap { 2 0.0 ( v3_zero ) pa pb n } } {}
    }
    : f d ( float_sqrt vv )
    ? > d 0.0 {} { ^ @ Gap { 2 0.0 ( v3_zero ) ( v3_zero ) ( v3_zero ) n } }
    : ~ V3 pa ( v3_scale ( get3 sx 12 ) u0 )
    ? > n 1 { = pa ( v3_mad pa ( get3 sx 15 ) u1 ) } {}
    ? > n 2 { = pa ( v3_mad pa ( get3 sx 18 ) u2 ) } {}
    ^ @ Gap { 1 d ( v3_scale v / -1.0 d ) pa ( v3_sub pa v ) n }
}

// Whether the origin is on the other side of a b c than d is (or d in its plane).
inline @ __outside V3 a V3 b V3 c V3 d → b {
    : V3 n ( v3_cross ( v3_sub b a ) ( v3_sub c a ) )
    : f o - 0.0 ( v3_dot a n )
    : f s ( v3_dot ( v3_sub d a ) n )
    ^ <= * o s 0.0
}

// ── EPA ──

inline @ __epa_corner Cvx a Cvx b V3 t Rot r V3 d ( Slice f ) ev i k → V3 {
    : V3 pa ( core_tip a d )
    : V3 pb ( v3_add t ( rot_mul r ( core_tip b ( rot_tmul r ( v3_scale d -1.0 ) ) ) ) )
    : V3 w ( v3_sub pa pb )
    ( set3 ev * 6 k w ) ( set3 ev + 3 * 6 k pa )
    ^ w
}

// One more face; F where it has no area.
@ __epa_face ( Slice f ) ev ( Slice f ) en ( Slice i ) ef i at i a i b i c → b {
    : V3 p ( get3 ev * 6 a )
    : V3 n ( v3_cross ( v3_sub ( get3 ev * 6 b ) p ) ( v3_sub ( get3 ev * 6 c ) p ) )
    : f l ( v3_len n )
    ( slice_put [i] ef * 4 at a ) ( slice_put [i] ef + * 4 at 1 b ) ( slice_put [i] ef + * 4 at 2 c ) ( slice_put [i] ef + * 4 at 3 1 )
    ? > l 1.0e-18 {} { ^ F }
    : V3 u ( v3_scale n / 1.0 l )
    ( set3 en * 4 at u )
    ( slice_put [f] en + * 4 at 3 ( v3_dot u p ) )
    ^ T
}

inline @ __axis i k → V3 {
    : f s ? < k 3 1.0 -1.0
    : i a % k 3
    ^ @ V3 { ? == a 0 s 0.0 ? == a 1 s 0.0 ? == a 2 s 0.0 }
}

// The shortest way out of each other for two cores that meet; `n` corners of a
// simplex are left in the room to work in. State 1, with a `dist` of 0 or less,
// or 0 where there is none to be found.
simd @ way_out Cvx a Cvx b V3 t Rot r i n0 Work work → Gap {
    : Gap none @ Gap { 0 0.0 ( v3_zero ) ( v3_zero ) ( v3_zero ) 0 }
    : ( Slice f ) sx ( slice_from_vec [f] . work sx )
    : ( Slice f ) ev ( slice_window [f] ( slice_from_vec [f] . work ev ) 0 * 6 EPA_CORNERS )
    : ( Slice f ) en ( slice_window [f] ( slice_from_vec [f] . work en ) 0 * 4 EPA_FACES )
    : ( Slice i ) ef ( slice_window [i] ( slice_from_vec [i] . work ef ) 0 * 4 EPA_FACES )
    : ( Slice i ) ee ( slice_window [i] ( slice_from_vec [i] . work ee ) 0 * 2 EPA_FACES )
    : ~ i n n0
    : ~ i k 0
    ~ < k n { ( set3 ev * 6 k ( get3 sx * 3 k ) ) ( set3 ev + 3 * 6 k ( get3 sx + 12 * 3 k ) ) = k + k 1 }
    // corners until they span a solid
    = k 0
    ~ & < n 2 < k 6 {
        : V3 w ( __epa_corner a b t r ( __axis k ) ev n )
        ? | == n 0 > ( v3_dist w ( get3 ev 0 ) ) 1.0e-9 { = n + n 1 } {}
        = k + k 1
    }
    ? < n 2 { ^ none } {}
    ? == n 2 {
        : V3 u ( v3_unit ( v3_sub ( get3 ev 6 ) ( get3 ev 0 ) ) )
        : V3 bx ( v3_basis_x u )
        : V3 by ( v3_basis_y u )
        = k 0
        ~ & < n 3 < k 4 {
            : V3 d ? == k 0 bx ? == k 1 by ? == k 2 ( v3_neg bx ) ( v3_neg by )
            : V3 w ( __epa_corner a b t r d ev n )
            ? > ( v3_len ( v3_cross u ( v3_sub w ( get3 ev 0 ) ) ) ) 1.0e-9 { = n 3 } {}
            = k + k 1
        }
    } {}
    ? < n 3 { ^ none } {}
    ? == n 3 {
        : V3 m ( v3_unit ( v3_cross ( v3_sub ( get3 ev 6 ) ( get3 ev 0 ) ) ( v3_sub ( get3 ev 12 ) ( get3 ev 0 ) ) ) )
        = k 0
        ~ & < n 4 < k 2 {
            : V3 w ( __epa_corner a b t r ? == k 0 m ( v3_neg m ) ev 3 )
            ? > ( float_abs ( v3_dot m ( v3_sub w ( get3 ev 0 ) ) ) ) 1.0e-9 { = n 4 } {}
            = k + k 1
        }
    } {}
    ? < n 4 { ^ none } {}
    // facing outwards
    : V3 q0 ( get3 ev 0 )
    : f vol ( v3_dot ( v3_cross ( v3_sub ( get3 ev 6 ) q0 ) ( v3_sub ( get3 ev 12 ) q0 ) ) ( v3_sub ( get3 ev 18 ) q0 ) )
    : i one ? > vol 0.0 2 1
    : i two ? > vol 0.0 1 2
    : b g0 ( __epa_face ev en ef 0 0 one two )
    : b g1 ( __epa_face ev en ef 1 0 3 one )
    : b g2 ( __epa_face ev en ef 2 one 3 two )
    : b g3 ( __epa_face ev en ef 3 two 3 0 )
    ? & & & g0 g1 g2 g3 {} { ^ none }
    : ~ i nf 4
    : ~ i best 0
    ~ T {
        = best -1
        : ~ f d 1.0e300
        = k 0
        ~ < k nf {
            ? & == 1 ( slice_at [i] ef + * 4 k 3 ) < ( slice_at [f] en + * 4 k 3 ) d { = d ( slice_at [f] en + * 4 k 3 ) = best k } {}
            = k + k 1
        }
        ? < best 0 { ^ none } {}
        ? >= n EPA_CORNERS { break } {}
        : V3 m ( get3 en * 4 best )
        : V3 w ( __epa_corner a b t r m ev n )
        ? <= - ( v3_dot w m ) d + 1.0e-9 * 1.0e-6 ( float_abs d ) { break } {}
        // the faces w is outside of go; the edges left with one face are the rim
        : ~ i ne 0
        = k 0
        ~ < k nf {
            : i f4 * 4 k
            ? & == 1 ( slice_at [i] ef + f4 3 ) > - ( v3_dot ( get3 en f4 ) w ) ( slice_at [f] en + f4 3 ) 1.0e-12 {
                ( slice_put [i] ef + f4 3 0 )
                : ~ i e 0
                ~ < e 3 {
                    : i x ( slice_at [i] ef + f4 e )
                    : i y ( slice_at [i] ef + f4 % + e 1 3 )
                    : ~ i j 0
                    : ~ b both F
                    ~ < j ne {
                        ? & == ( slice_at [i] ee * 2 j ) y == ( slice_at [i] ee + * 2 j 1 ) x {
                            = ne - ne 1
                            ( slice_put [i] ee * 2 j ( slice_at [i] ee * 2 ne ) )
                            ( slice_put [i] ee + * 2 j 1 ( slice_at [i] ee + * 2 ne 1 ) )
                            = both T
                            break
                        } {}
                        = j + j 1
                    }
                    ? both {} {
                        ? >= ne EPA_FACES { ^ none } {}
                        ( slice_put [i] ee * 2 ne x ) ( slice_put [i] ee + * 2 ne 1 y )
                        = ne + ne 1
                    }
                    = e + e 1
                }
            } {}
            = k + k 1
        }
        ? == ne 0 { break } {}
        = k 0
        : ~ i slot 0
        : ~ b good T
        ~ & good < k ne {
            ~ & < slot nf == 1 ( slice_at [i] ef + * 4 slot 3 ) { = slot + slot 1 }
            ? >= slot EPA_FACES { = good F } {
                = good ( __epa_face ev en ef slot ( slice_at [i] ee * 2 k ) ( slice_at [i] ee + * 2 k 1 ) n )
                ? == slot nf { = nf + nf 1 } {}
            }
            = k + k 1
        }
        = n + n 1
        ? good {} { ( slice_put [i] ef + * 4 best 3 1 ) break }
    }
    : V3 m ( get3 en * 4 best )
    : f d ( slice_at [f] en + * 4 best 3 )
    : i ia ( slice_at [i] ef * 4 best )
    : i ib ( slice_at [i] ef + * 4 best 1 )
    : i ic ( slice_at [i] ef + * 4 best 2 )
    : V3 p ( v3_scale m d )
    : Nearest3 q ( near_triangle ( v3_sub ( get3 ev * 6 ia ) p ) ( v3_sub ( get3 ev * 6 ib ) p ) ( v3_sub ( get3 ev * 6 ic ) p ) )
    : V3 pa ( v3_mad ( v3_mad ( v3_scale ( get3 ev + 3 * 6 ia ) . q u ) ( get3 ev + 3 * 6 ib ) . q v ) ( get3 ev + 3 * 6 ic ) . q w )
    ^ @ Gap { 1 - 0.0 ( f_max d 0.0 ) m pa ( v3_sub pa p ) 0 }
}

// ── the face a shape turns to a direction ──

inline @ __pt ( Slice f ) o i k V3 p → v { ( set3 o + 4 * 4 k p ) ( slice_put [f] o + 7 * 4 k # f k ) }

// Its corners, counter-clockwise round the normal in front of them. A side of a
// cylinder and a capsule have two, a ball none.
simd @ face_towards Cvx c V3 d ( Slice f ) o → i {
    ? == . c kind K_BOX {
        : f ax ( float_abs . d x )
        : f ay ( float_abs . d y )
        : f az ( float_abs . d z )
        : f hx . . c h x
        : f hy . . c h y
        : f hz . . c h z
        ? & >= ax ay >= ax az {
            : f s ? < . d x 0.0 -1.0 1.0
            : f x * s hx
            ( set3 o 0 @ V3 { s 0.0 0.0 } )
            ( __pt o 0 @ V3 { x * s - 0.0 hy - 0.0 hz } ) ( __pt o 1 @ V3 { x * s hy - 0.0 hz } ) ( __pt o 2 @ V3 { x * s hy hz } ) ( __pt o 3 @ V3 { x * s - 0.0 hy hz } )
        } ? >= ay az {
            : f s ? < . d y 0.0 -1.0 1.0
            : f y * s hy
            ( set3 o 0 @ V3 { 0.0 s 0.0 } )
            ( __pt o 0 @ V3 { - 0.0 hx y * s - 0.0 hz } ) ( __pt o 1 @ V3 { - 0.0 hx y * s hz } ) ( __pt o 2 @ V3 { hx y * s hz } ) ( __pt o 3 @ V3 { hx y * s - 0.0 hz } )
        } {
            : f s ? < . d z 0.0 -1.0 1.0
            : f z * s hz
            ( set3 o 0 @ V3 { 0.0 0.0 s } )
            ( __pt o 0 @ V3 { * s - 0.0 hx - 0.0 hy z } ) ( __pt o 1 @ V3 { * s hx - 0.0 hy z } ) ( __pt o 2 @ V3 { * s hx hy z } ) ( __pt o 3 @ V3 { * s - 0.0 hx hy z } )
        }
        ^ 4
    } {}
    ? == . c kind K_BALL { ^ 0 } {}
    ? == . c kind K_CAPSULE {
        ( __pt o 0 @ V3 { 0.0 - 0.0 . . c h y 0.0 } ) ( __pt o 1 @ V3 { 0.0 . . c h y 0.0 } )
        ^ 2
    } {}
    ? == . c kind K_TRIANGLE {
        : b back < ( v3_dot . c n d ) 0.0
        ( set3 o 0 ? back ( v3_neg . c n ) . c n )
        ( __pt o 0 . c a ) ( __pt o 1 ? back . c c . c b ) ( __pt o 2 ? back . c b . c c )
        ^ 3
    } {}
    ? == . c kind K_CYLINDER {
        : f l ( float_sqrt + * . d x . d x * . d z . d z )
        : f y ( float_abs . d y )
        : f rad . . c h x
        ? < y * 0.25 l {
            : f k / rad l
            ( __pt o 0 @ V3 { * k . d x - 0.0 . . c h y * k . d z } ) ( __pt o 1 @ V3 { * k . d x . . c h y * k . d z } )
            ^ 2
        } {}
        // eight corners of the round end, one of them where it dips deepest
        : f s ? < . d y 0.0 -1.0 1.0
        : b dips > l * 0.02 y
        : f cx ? dips / . d x l 1.0
        : f cz ? dips / . d z l 0.0
        ( set3 o 0 @ V3 { 0.0 s 0.0 } )
        : ~ f x * rad cx
        : ~ f z * rad cz
        : ~ i k 0
        ~ < k 8 {
            ( __pt o k @ V3 { x * s . . c h y z } )
            // an eighth of a turn, counter-clockwise from outside
            : f nx * 0.7071067811865476 + x * s z
            = z * 0.7071067811865476 - z * s x
            = x nx
            = k + k 1
        }
        ^ 8
    } {}
    : i nf - ( slice_len [i] . c starts ) 1
    : ~ i at 0
    : ~ f best -1.0e300
    : ~ i k 0
    ~ < k nf {
        : f x ( v3_dot d ( get3 . c plane * 4 k ) )
        ? > x best { = best x = at k } {}
        = k + k 1
    }
    ( set3 o 0 ( get3 . c plane * 4 at ) )
    : i from ( slice_at [i] . c starts at )
    : i n - ( slice_at [i] . c starts + at 1 ) from
    = k 0
    ~ < k n {
        : i v ( slice_at [i] . c loops + from k )
        ( set3 o + 4 * 4 k ( get3 . c full * 3 v ) )
        ( slice_put [f] o + 7 * 4 k # f v )
        = k + k 1
    }
    ^ n
}

// Cuts the polygon in `from` (n corners of x y z name) at the plane through p:
// what is on the side of m stays. A line (n = 2) stays a line.
simd @ _cut_at ( Slice f ) from i n ( Slice f ) to V3 p V3 m f mark → i {
    : ~ i out 0
    : i last ? == n 2 1 n
    : ~ i k 0
    ? == n 0 { ^ 0 } {}
    : ~ V3 a ( get3 from 0 )
    : ~ f da ( v3_dot m ( v3_sub a p ) )
    ? & == n 2 >= da 0.0 { ( set3 to 0 a ) ( slice_put [f] to 3 ( slice_at [f] from 3 ) ) = out 1 } {}
    ~ < k last {
        : i j ? == + k 1 n 0 + k 1
        : V3 b ( get3 from * 4 j )
        : f db ( v3_dot m ( v3_sub b p ) )
        ? != >= da 0.0 >= db 0.0 {
            ( set3 to * 4 out ( v3_mad a ( v3_sub b a ) / da - da db ) )
            ( slice_put [f] to + 3 * 4 out + mark ( slice_at [f] from + 3 * 4 ? >= da 0.0 k j ) )
            = out + out 1
        } {}
        ? >= db 0.0 {
            ( set3 to * 4 out b )
            ( slice_put [f] to + 3 * 4 out ( slice_at [f] from + 3 * 4 j ) )
            = out + out 1
        } {}
        = a b
        = da db
        = k + k 1
    }
    ^ out
}

inline @ __touch ( Slice f ) mf i k V3 p f gap f name → v {
    ( set3 mf + 4 * 5 k p ) ( slice_put [f] mf + 7 * 5 k gap ) ( slice_put [f] mf + 8 * 5 k name )
}

// They do not touch, nor will before one moves by more than gap - margin.
inline @ __free Work work V3 n f gap → v {
    : ( Slice f ) mf ( slice_from_vec [f] . work mf )
    ( set3 mf 0 n )
    ( slice_put [f] mf 3 gap )
}

// Where a and b touch, or will within `margin`: how many points, at most four.
// In work.mf then: the normal, from a to b, and for each point x y z (halfway
// between the two surfaces), the gap (below 0: how deep) and a name that stays
// the same while the same corners and edges meet. With no points, how far they are
// apart at least stands behind the normal.
simd @ touch_points Cvx a Cvx b V3 t Rot r V3 guess f margin Work work → i {
    // (from here on which side b is on is asked of its middle)
    : V3 mid ? == . b kind K_HULL ( v3_add t ( rot_mul r . b a ) ) t
    : f far + margin + + . a r . b r + . a slack . b slack
    : ~ Gap g ( gap_between a b t r guess far work )
    ? == . g state 0 { ( __free work . g n - . g dist - far margin ) ^ 0 } {}
    : b deep == . g state 2
    ? deep {
        = g ( way_out a b t r . g corners work )
        ? == . g state 0 {
            // flat on flat: along the line of the middles
            = g @ Gap { 1 0.0 ? == . a kind K_TRIANGLE . a n ( v3_unit ? == . a kind K_HULL ( v3_sub mid . a a ) mid ) t t 0 }
        } {}
    } {}
    : ~ V3 n . g n
    : ~ V3 pa . g pa
    : ~ V3 pb . g pb
    ? == . a kind K_TRIANGLE {
        : V3 tn . a n
        : b both != 0 & . a edges 8
        : f above ( v3_dot tn ( v3_sub mid . a a ) )
        ? & < above 0.0 ! both { ( __free work tn - margin above ) ^ 0 } {}
        : V3 up ? < above 0.0 ( v3_neg tn ) tn
        ? ( __edge_counts a pa n up deep ) {} {
            = n up
            // the deepest point of b, and below it the plane
            = pb ( v3_add t ( rot_mul r ( core_tip b ( rot_tmul r ( v3_neg n ) ) ) ) )
            = pa ( v3_mad pb n - 0.0 ( v3_dot n ( v3_sub pb . a a ) ) )
        }
    } {}
    ^ ( __points a b t r n pa pb margin work )
}

// Whether a triangle may push along n where n is not its own normal: at an edge
// that sticks out. (One that lies flat between two triangles never does.)
@ __edge_counts Cvx a V3 p V3 n V3 up b deep → b {
    : f along ( v3_dot n up )
    ? > along 0.99999 { ^ T } {}
    ? == 0 & . a edges 7 { ^ F } {}
    ? < along ? deep 0.7 0.0 { ^ F } {}
    : ~ b ok F
    : ~ b any F
    : ~ i k 0
    ~ < k 3 {
        : V3 q ? == k 0 . a a ? == k 1 . a b . a c
        : V3 e ( v3_sub ? == k 0 . a b ? == k 1 . a c . a a q )
        : V3 in ( v3_cross . a n e )
        : f l2 ( v3_dot in in )
        : f d ( v3_dot in ( v3_sub p q ) )
        ? <= d * 1.0e-6 l2 { = any T ? != 0 & . a edges << 1 k { = ok T } {} } {}
        = k + k 1
    }
    ^ & any ok
}

// How far apart a and b are along n.
inline @ __apart Cvx a Cvx b V3 t Rot r V3 n → f {
    ^ - - ( v3_dot t n ) ( reach_along b ( v3_neg ( rot_tmul r n ) ) ) ( reach_along a n )
}

simd @ __points Cvx a Cvx b V3 t Rot r V3 found V3 pa V3 pb f margin Work work → i {
    : ( Slice f ) mf ( slice_from_vec [f] . work mf )
    : ( Slice f ) fa ( slice_from_vec [f] . work pa )
    : ( Slice f ) fb ( slice_from_vec [f] . work pb )
    : i na ( face_towards a found fa )
    : i nb ( face_towards b ( v3_neg ( rot_tmul r found ) ) fb )
    // Near an edge the cores' normal leans over it, though the bodies stand flat
    // on each other. The normal of a face is taken wherever it says as much.
    : ~ V3 n found
    : ~ f gap ( __apart a b t r n )
    ? & > na 2 != . a kind K_TRIANGLE {
        : V3 m ( get3 fa 0 )
        : f g ( __apart a b t r m )
        ? >= + g FLAT gap { = n m = gap + g FLAT } {}
    } {}
    ? > nb 2 {
        : V3 m ( v3_neg ( rot_mul r ( get3 fb 0 ) ) )
        : f g ( __apart a b t r m )
        ? >= + g FLAT gap { = n m = gap g } {}
    } {}
    : V3 bn ( rot_tmul r n )
    : f ea ( reach_along a n )
    : f eb - ( v3_dot t n ) ( reach_along b ( v3_neg bn ) )
    = gap - eb ea
    ( set3 mf 0 n )
    ? > gap margin { ( __free work n gap ) ^ 0 } {}
    // the nearest points, moved out to the surfaces
    : V3 sa ( v3_mad pa n - ea ( v3_dot pa n ) )
    : V3 sb ( v3_mad pb n - eb ( v3_dot pb n ) )
    : V3 mid ( v3_scale ( v3_add sa sb ) 0.5 )
    ( __touch mf 0 mid gap 9999.0 )
    ? | == . a kind K_BALL == . b kind K_BALL { ^ 1 } {}
    // b's face into a's frame; round shapes out to their surface
    : ~ i k 0
    ~ < k nb { ( set3 fb + 4 * 4 k ( v3_mad ( v3_add t ( rot_mul r ( get3 fb + 4 * 4 k ) ) ) n - 0.0 . b r ) ) = k + k 1 }
    ? > . a r 0.0 { = k 0 ~ < k na { ( add3 fa + 4 * 4 k ( v3_scale n . a r ) ) = k + k 1 } } {}
    : f qa ? > na 2 ( v3_dot n ( get3 fa 0 ) ) 0.0
    : f qb ? > nb 2 - 0.0 ( v3_dot bn ( get3 fb 0 ) ) 0.0
    ? & < qa 0.15 < qb 0.15 {
        ? & == na 2 == nb 2 { ^ ( __along_line mf fa fb n margin ) } {}
        ^ 1
    } {}
    : b first >= qa * 0.98 qb
    : ( Slice f ) rf ? first fa fb
    : ( Slice f ) in ? first fb fa
    : i nr ? first na nb
    : ~ i ni ? first nb na
    : V3 rn ? first ( get3 fa 0 ) ( rot_mul r ( get3 fb 0 ) )
    : V3 up ? first n ( v3_neg n )
    : V3 r0 ( get3 rf 4 )
    : ~ ( Slice f ) from ( slice_from_vec [f] . work c0 )
    : ~ ( Slice f ) to ( slice_from_vec [f] . work c1 )
    = k 0
    ~ < k ni { ( set3 from * 4 k ( get3 in + 4 * 4 k ) ) ( slice_put [f] from + 3 * 4 k ( slice_at [f] in + 7 * 4 k ) ) = k + k 1 }
    = k 0
    ~ & < k nr > ni 0 {
        : V3 p ( get3 rf + 4 * 4 k )
        : V3 q ( get3 rf + 4 * 4 ? == + k 1 nr 0 + k 1 )
        = ni ( _cut_at from ni to p ( v3_cross up ( v3_sub q p ) ) * 256.0 # f + k 1 )
        : ( Slice f ) was from
        = from to
        = to was
        = k + k 1
        ? > ni FACE_MOST { = ni FACE_MOST } {}
    }
    // each corner along the normal onto the other face
    : f per / 1.0 ( v3_dot rn n )
    : ~ i m 0
    : ~ f low 1.0e300
    = k 0
    ~ < k ni {
        : V3 q ( get3 from * 4 k )
        : f s * per ( v3_dot rn ( v3_sub r0 q ) )
        : f d ? first - 0.0 s s
        ? <= d margin {
            ( __touch mf m ( v3_mad q n * 0.5 s ) d + ( slice_at [f] from + 3 * 4 k ) ? first 0.0 65536.0 )
            = low ( f_min low d )
            = m + m 1
        } {}
        = k + k 1
    }
    // edges that cross: their nearest points are no corner of either face
    ? > low + gap + 1.0e-6 * 0.05 ( float_abs gap ) {
        ( __touch mf m mid gap 9999.0 )
        = m + m 1
    } {}
    ? > m 4 { ( _four_of mf m n ) ^ 4 } {}
    ^ m
}

// Two rounded edges: two points where they lie side by side.
@ __along_line ( Slice f ) mf ( Slice f ) fa ( Slice f ) fb V3 n f margin → i {
    : V3 a0 ( get3 fa 4 )
    : V3 a1 ( get3 fa 8 )
    : V3 b0 ( get3 fb 4 )
    : V3 b1 ( get3 fb 8 )
    : V3 u ( v3_sub a1 a0 )
    : V3 v ( v3_sub b1 b0 )
    : f uu ( v3_dot u u )
    : f vv ( v3_dot v v )
    : V3 x ( v3_cross u v )
    ? < ( v3_dot x x ) * 0.0025 * uu vv {} { ^ 1 }
    : f s0 ( v3_dot u ( v3_sub b0 a0 ) )
    : f s1 ( v3_dot u ( v3_sub b1 a0 ) )
    : b turned < s1 s0
    : f lo ( f_max 0.0 ? turned s1 s0 )
    : f hi ( f_min uu ? turned s0 s1 )
    ? > - hi lo * 0.01 uu {} { ^ 1 }
    : f w / 1.0 - s1 s0
    : V3 p ( v3_mad a0 u / lo uu )
    : V3 q ( v3_mad a0 u / hi uu )
    : V3 pb ( v3_mad b0 v * w - lo s0 )
    : V3 qb ( v3_mad b0 v * w - hi s0 )
    : f dp ( v3_dot n ( v3_sub pb p ) )
    : f dq ( v3_dot n ( v3_sub qb q ) )
    ? & <= dp margin <= dq margin {} { ^ 1 }
    ( __touch mf 0 ( v3_scale ( v3_add p pb ) 0.5 ) dp 1.0 )
    ( __touch mf 1 ( v3_scale ( v3_add q qb ) 0.5 ) dq 2.0 )
    ^ 2
}

inline @ __swap_touch ( Slice f ) mf i a i b → v {
    ? == a b {} {
        : ~ i k 0
        ~ < k 5 {
            : f x ( slice_at [f] mf + + 4 * 5 a k )
            ( slice_put [f] mf + + 4 * 5 a k ( slice_at [f] mf + + 4 * 5 b k ) )
            ( slice_put [f] mf + + 4 * 5 b k x )
            = k + k 1
        }
    }
}

// The four of m points that hold best: a deep one, the one furthest from it, and
// the ones furthest out on both sides of the line between them.
@ _four_of ( Slice f ) mf i m V3 n → v {
    : ~ V3 mid ( v3_zero )
    : ~ i k 0
    ~ < k m { = mid ( v3_add mid ( get3 mf + 4 * 5 k ) ) = k + k 1 }
    = mid ( v3_scale mid / 1.0 # f m )
    : ~ f size 1.0e-12
    = k 0
    ~ < k m { : V3 d ( v3_sub ( get3 mf + 4 * 5 k ) mid ) = size ( f_max size ( v3_dot d d ) ) = k + k 1 }
    : f root ( float_sqrt size )
    : ~ f best -1.0e300
    : ~ i at 0
    = k 0
    ~ < k m {
        : V3 d ( v3_sub ( get3 mf + 4 * 5 k ) mid )
        : f x - / ( v3_dot d d ) size * 4.0 / ( slice_at [f] mf + 7 * 5 k ) root
        ? > x + best 1.0e-6 { = best x = at k } {}
        = k + k 1
    }
    ( __swap_touch mf 0 at )
    : V3 p ( get3 mf 4 )
    = best -1.0
    = k 1
    ~ < k m {
        : V3 d ( v3_sub ( get3 mf + 4 * 5 k ) p )
        : f x ( v3_dot d d )
        ? > x * best 1.000001 { = best x = at k } {}
        = k + k 1
    }
    ( __swap_touch mf 1 at )
    : V3 side ( v3_cross n ( v3_sub ( get3 mf 9 ) p ) )
    = best -1.0
    = k 2
    ~ < k m {
        : f x ( float_abs ( v3_dot side ( v3_sub ( get3 mf + 4 * 5 k ) p ) ) )
        ? > x * best 1.000001 { = best x = at k } {}
        = k + k 1
    }
    ( __swap_touch mf 2 at )
    : f sg ? < ( v3_dot side ( v3_sub ( get3 mf 14 ) p ) ) 0.0 1.0 -1.0
    = best -1.0e300
    = k 3
    ~ < k m {
        : f x * sg ( v3_dot side ( v3_sub ( get3 mf + 4 * 5 k ) p ) )
        ? > x + best 1.0e-9 { = best x = at k } {}
        = k + k 1
    }
    ( __swap_touch mf 3 at )
}
