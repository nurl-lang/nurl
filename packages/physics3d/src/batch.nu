// physics3d/batch.nu — the pieces a step is cut into, and how contacts are met.
//
// The awake bodies are cut into parts, each a room of its own with the state of
// its bodies. A batch holds the contacts and joints between two parts, or those
// within one. A thread that works on a batch has it and its parts for itself;
// batches of one colour share no part. So threads change bodies side by side
// without ever changing the same one, and in an order that does not depend on
// how many they are.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `num.nu`
$ `solid.nu`
$ `convex.nu`
$ `core.nu`

// A body in a part. Place 0 is what never moves, then the kinematic ones, then
// the part's own. v, w, moved by (3), turned by (3 × 3), 1/mass, inverse inertia
// (6), what the contacts will push with in the next sub-step: v (3), w (3); kind (0:
// stands, 1: kinematic, 2: dynamic, and a half more once it has turned far).
: i BS 32

: i X_W 3

: i X_DP 6

: i X_DR 9

: i X_INV 18

: i X_IW 19

: i X_AV 25

: i X_AW 28

: i X_KIND 31

// …rotation now, at the start, inertia (6), its inverse (6), acceleration (3),
// turning by a torque (3), drag, spin drag, where it began (3), whether its
// inertia is the same all round, speed before the contacts changed it (3), and
// what the diagonal of its turn since the start adds up to when that is far.
: i BC 36

: Room {
    ( Vec i ) ids
    ( Vec f ) bs
    ( Vec f ) bc
    ( Vec f ) out  // what the step made of each: pose, velocity, inverse inertia
    ( Vec i ) wide  // shapes that need a new box, and the boxes
    ( Vec f ) wbox
    ( Vec i ) fast  // bodies that may have gone through something
    ( Vec i ) sid  // the shapes of its bodies, and where they are now
    ( Vec f ) shapes
    ( Vec i ) spun  // places of the bodies that have turned far since the step began
}

// Contact as the solver has it: normal, a direction along the surface, centre of
// a from that of b (3), middle of the points from a (3); then the numbers below;
// then by fours, one for each point: x y z of its place from a, x y z of the turn
// a push there gives, gap, push, largest push, speed they came together with,
// distance from the middle; then how much a push at one point changes the speed at
// another: (0,0) (0,1) (0,2) (0,3) (1,1) (1,2) (1,3) (2,2) (2,3) (3,3), where
// (k,k) is one over it.
: i KF 91

: i KI 4  // body places, points, contact (+ 1<<40 where a and b are swapped)

: i F_K 12

: i F_TWIST 15

: i F_MU 16

: i F_ROLL 17

: i F_T1 18

: i F_T2 19

: i F_TW 20

: i F_RO 21

: i F_RATE 24

: i F_NIGH 25

: i F_SLOP 26

: i F_BOUNCE 27

: i F_KROLL 28

: i F_R 34

: i F_X 46

: i F_GAP 58

: i F_PUSH 62

: i F_TOP 66

: i F_CAME 70

: i F_ARM 74

: i F_A 78

: i F_ROUND 89  // how far a and b are round there: what turns with them, but looks the same

: i F_PULL 88  // how gravity changes the speed they come together with

: Batch {
    ( Vec i ) ci
    ( Vec f32 ) cf
    ( Vec f ) cl
    ( Vec i ) ki
    ( Vec f32 ) kf
    ( Vec f32 ) kb  // kf as it was when the step began, where bodies turn far in it
    ( Vec f ) arms  // room for the points of one contact
    ( Vec i ) jl  // joints: number, body places, whether swapped
    ( Vec f ) jr
    ( Vec i ) gone  // contacts that ended: their keys
    ( Vec i ) di  // …and those whose bodies sleep
    ( Vec f32 ) df
    ( Vec f ) dl
    ( Vec i ) wake
    ( Vec i ) ev
    ( Vec f ) evf
    ( Vec i ) n
}

// Places in a batch's `n`.
: i N_PA 0

: i N_PB 1

: i N_COLOR 2

: i N_HOPS 3  // contacts that may bounce

: i N_TOUCH 4

: i N_POINTS 5

// What a thread finds that has no batch yet: new pairs, bodies stopped in flight.
: Out { ( Vec i ) at ( Vec f ) num }

@ room_new → Room { ^ @ Room { ( vec_new [i] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] ) } }

@ batch_new → Batch {
    ^ @ Batch {
        ( vec_new [i] ) ( vec_new [f32] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [f32] ) ( vec_new [f32] ) ( vec_zeroed [f] 48 ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [f32] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_zeroed [i] 8 )
    }
}

@ out_new → Out { ^ @ Out { ( vec_new [i] ) ( vec_new [f] ) } }

@ more_f32 ( Vec f32 ) v i n → v { : b _r ( vec_resize_zeroed [f32] v + ( vec_len [f32] v ) n ) }

// ── new pairs ──

// The pairs shape s came near to with its new box: shape a, shape b, triangle.
simd @ find_pairs Core c i s Work w ( Vec i ) out → v {
    ? < ( _si c s S_BODY ) 0 { ^ } {}
    : Box3 b ( getbox ( slice_from_vec [f] . c sb ) * 6 s )
    ( vec_clear [i] . w found )
    : ~ i k 0
    ~ < k 3 { ( tree_meets ( vec_at [Tree] . c trees k ) b . w found . w stack ) = k + k 1 }
    : i n ( vec_len [i] . w found )
    = k 0
    ~ < k n {
        : i o ( vec_at [i] . w found k )
        = k + k 1
        ? | == o s & < o s == 1 ( vec_at [i] . c mark o ) { continue } {}
        ? ( may_touch c s o ) {} { continue }
        : b fs >= ( _si c s S_KIND ) K_MESH
        : b fo >= ( _si c o S_KIND ) K_MESH
        ? | fs fo {
            : i flat ? fs s o
            : i other ? fs o s
            ( __flat_pairs c flat other w out )
        } {
            : i x ? < s o s o
            : i y ? < s o o s
            ? ( set_has . c pairs ( pair_key x y 0 ) ) {} { ( vec_push [i] out x ) ( vec_push [i] out y ) ( vec_push [i] out 0 ) }
        }
    }
}

@ __flat_pairs Core c i flat i other Work w ( Vec i ) out → v {
    : i at ( vec_len [i] . w found )
    : Placing p ( shape_now c flat )
    : Box3 b ( getbox ( slice_from_vec [f] . c sb ) * 6 other )
    ( geo_near . c geo ( _si c flat S_GEO ) ( box_seen_from b p ) . w found . w stack )
    : ~ i k at
    ~ < k ( vec_len [i] . w found ) {
        : i t ( vec_at [i] . w found k )
        ? ( set_has . c pairs ( pair_key flat other t ) ) {} { ( vec_push [i] out flat ) ( vec_push [i] out other ) ( vec_push [i] out t ) }
        = k + k 1
    }
    : b _t ( vec_truncate [i] . w found at )
}

// The box around b as it is seen from p.
@ box_seen_from Box3 b Placing p → Box3 {
    : Rot r ( rot_of . p q )
    : V3 h ( v3_scale ( v3_sub . b hi . b lo ) 0.5 )
    : V3 m ( rot_tmul r ( v3_sub ( v3_scale ( v3_add . b hi . b lo ) 0.5 ) . p p ) )
    : V3 e @ V3 {
        + + * . h x ( float_abs . . r x x ) * . h y ( float_abs . . r x y ) * . h z ( float_abs . . r x z )
        + + * . h x ( float_abs . . r y x ) * . h y ( float_abs . . r y y ) * . h z ( float_abs . . r y z )
        + + * . h x ( float_abs . . r z x ) * . h y ( float_abs . . r z y ) * . h z ( float_abs . . r z z )
    }
    ^ @ Box3 { ( v3_sub m e ) ( v3_add m e ) }
}

// ── contacts ──

// How two shapes may still be near: their boxes meet.
@ __still_near Core c i sa i sb i t → b {
    : ( Slice f ) bx ( slice_from_vec [f] . c sb )
    : Box3 b ( getbox bx * 6 sb )
    ? < ( _si c sa S_KIND ) K_MESH { ^ ( box3_meet ( getbox bx * 6 sa ) b ) } {}
    : Placing p ( shape_now c sa )
    : Tri3 tr ( geo_triangle . c geo ( _si c sa S_GEO ) t )
    : V3 x ( v3_add . p p ( quat_turned . p q . tr a ) )
    : V3 y ( v3_add . p p ( quat_turned . p q . tr b ) )
    : V3 z ( v3_add . p p ( quat_turned . p q . tr c ) )
    ^ ( box3_meet @ Box3 { ( v3_min x ( v3_min y z ) ) ( v3_max x ( v3_max y z ) ) } b )
}

@ cvx_at Core c i s → Cvx {
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    ^ ( cvx_of . c geo ( _si c s S_KIND ) ( slice_at [f] w 0 ) ( slice_at [f] w 1 ) ( slice_at [f] w 2 ) ( _si c s S_GEO ) )
}

// Whether a kinematic body is on its way.
@ _going Core c i k → b {
    ? == KINEMATIC ( _bi c k B_MOTION ) {} { ^ F }
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN k VN )
    ^ > + ( v3_dot ( get3 w 0 ) ( get3 w 0 ) ) ( v3_dot ( get3 w 3 ) ( get3 w 3 ) ) 0.0
}

// Everything between the parts of batch k: which contacts there still are, where
// they touch now, and what the solver needs of them.
simd @ meet_batch Core c inout Batch b i k Work w → v {
    // those that were given to it
    : i from ( vec_at [i] . c ps k )
    : i to ( vec_at [i] . c ps + k 1 )
    : ~ i j from
    ~ < j to {
        : i at ( vec_at [i] . c po j )
        ( vec_extend_range [i] . b ci . c pi * CI at CI )
        ( vec_extend_range [f32] . b cf . c pf * CF at CF )
        ( vec_extend_range [f] . b cl . c pl * CL at CL )
        = j + j 1
    }
    ? | == ( _n c M_CUT ) ( _n c M_STEP ) == & k 15 & 15 ( _n c M_STEP ) { ( _sort_batch c b w ) } {}
    ( vec_clear [i] . b ki ) ( vec_clear [f32] . b kf ) ( vec_clear [f32] . b kb ) ( vec_clear [i] . b gone ) ( vec_clear [i] . b di ) ( vec_clear [f32] . b df ) ( vec_clear [f] . b dl )
    ( vec_clear [i] . b wake ) ( vec_clear [i] . b ev ) ( vec_clear [f] . b evf )
    : ( Slice i ) nn ( slice_from_vec [i] . b n )
    ( slice_put [i] nn N_HOPS 0 ) ( slice_put [i] nn N_TOUCH 0 ) ( slice_put [i] nn N_POINTS 0 )
    : i second ( slice_at [i] nn N_PB )
    : b cross != second ( slice_at [i] nn N_PA )
    : ~ i n / ( vec_len [i] . b ci ) CI
    // room for all of them at once
    ( vec_reserve [i] . b ki * KI n ) ( vec_reserve [f32] . b kf * KF n )
    : ( Slice f ) sw ( slice_from_vec [f] . c sw )
    : f dt ( _par c P_DT )
    : i step ( _n c M_STEP )
    = j 0
    ~ < j n {
        : ( Slice f ) cl ( slice_window [f] ( slice_from_vec [f] . b cl ) * CL j CL )
        // most of them do not touch, and will not for a while
        ? != 0 & + step j 7 {
            : i both # i ( slice_at [f] cl 1 )
            : ( Slice f ) x ( slice_window [f] sw * SWN >> both 20 SWN )
            : ( Slice f ) y ( slice_window [f] sw * SWN & both 1048575 SWN )
            ? > ( slice_at [f] cl 0 ) + + ( slice_at [f] x W_TRIP ) ( slice_at [f] y W_TRIP ) + 0.02 * dt + ( slice_at [f] x W_PACE ) ( slice_at [f] y W_PACE ) {
                = j + j 1
                continue
            } {}
        } {}
        : ( Slice i ) ci ( slice_window [i] ( slice_from_vec [i] . b ci ) * CI j CI )
        : ( Slice f32 ) cf ( slice_window [f32] ( slice_from_vec [f32] . b cf ) * CF j CF )
        : i sa ( slice_at [i] ci 0 )
        : i sb ( slice_at [i] ci 1 )
        : i ba ( slice_at [i] ci 3 )
        : i bb ( slice_at [i] ci 4 )
        : b wa ( _awake c ba )
        : b wb ( _awake c bb )
        : b touched != 0 & C_TOUCH ( slice_at [i] ci 5 )
        : ~ b leaves F
        ? ( __still_near c sa sb ( slice_at [i] ci 2 ) ) {
            ? | wa wb {} {
                ? | ( _going c ba ) ( _going c bb ) {} {
                    // both asleep, or one asleep and the other never awake
                    ( vec_extend_range [i] . b di . b ci * CI j CI )
                    ( vec_extend_range [f32] . b df . b cf * CF j CF )
                    ( vec_extend_range [f] . b dl . b cl * CL j CL )
                    = leaves T
                }
            }
        } {
            ( vec_push [i] . b gone ( pair_key sa sb ( slice_at [i] ci 2 ) ) )
            ? touched { ( __event b c ci cf 2 ) } {}
            = leaves T
        }
        ? leaves {
            = n - n 1
            ? < j n {
                ( slice_move_record ( slice_from_vec [i] . b ci ) CI n j )
                ( _move_record32 ( slice_from_vec [f32] . b cf ) CF n j )
                ( _move_record_f ( slice_from_vec [f] . b cl ) CL n j )
            } {}
            : b _i ( vec_truncate [i] . b ci * CI n )
            : b _f ( vec_truncate [f32] . b cf * CF n )
            : b _l ( vec_truncate [f] . b cl * CL n )
        } {
            : b sensor != 0 & SENSOR | ( _si c sa S_FLAGS ) ( _si c sb S_FLAGS )
            : i m ( meet_contact c ci cf dt w )
            ( slice_put [f] cl 0 ? > m 0 0.0 + ( vec_at [f] . w num 0 ) + ( slice_at [f] sw + * SWN sa W_TRIP ) ( slice_at [f] sw + * SWN sb W_TRIP ) )
            : ~ f low 1.0
            : ~ i lk 0
            ~ < lk m { = low ( f_min low ( vec_at [f] . w num + 20 lk ) ) = lk + lk 1 }
            : b now ? sensor <= low 0.0 & > m 0 | <= low 0.0 & | touched > ( f32at cf 31 ) 0.0 < low 0.005
            ( f32put cf 31 0.0 )
            ? == now touched {} {
                ( slice_put [i] ci 5 ? now C_TOUCH 0 )
                ( __event b c ci cf ? now 1 2 )
            }
            ? now { ( slice_put [i] nn N_TOUCH + 1 ( slice_at [i] nn N_TOUCH ) ) } {}
            ? & > m 0 ! sensor {
                // a body asleep that something comes to: wake it
                ? == wa wb {} {
                    : i o ? wa bb ba
                    ? & == DYNAMIC ( _bi c o B_MOTION ) <= low + 0.001 ( __closing c sa sb ba bb dt ) { ( vec_push [i] . b wake o ) } {}
                }
                ? | wa wb {
                    ( more_i . b ki KI ) ( more_f32 . b kf KF )
                    : i at - ( vec_len [f32] . b kf ) KF
                    : b swap & cross & wa == second ( _bi c ba B_PART )
                    : i hop ( ready_contact c ci cf m swap w ( slice_window [i] ( slice_from_vec [i] . b ki ) - ( vec_len [i] . b ki ) KI KI ) ( slice_window [f32] ( slice_from_vec [f32] . b kf ) at KF ) j )
                    ( slice_put [i] nn N_HOPS + hop ( slice_at [i] nn N_HOPS ) )
                    ( slice_put [i] nn N_POINTS + m ( slice_at [i] nn N_POINTS ) )
                } {
                    // something kinematic at a sleeping body
                    : i o ? == DYNAMIC ( _bi c ba B_MOTION ) ba bb
                    ? <= low + 0.001 ( __closing c sa sb ba bb dt ) { ( vec_push [i] . b wake o ) } {}
                }
            } {}
            = j + j 1
        }
    }
}

// The contacts of a batch from the ground up: a round there and one back then
// carry a push through all that is piled up.
@ _sort_batch Core c Batch b Work w → v {
    : i n / ( vec_len [i] . b ci ) CI
    ? < n 2 { ^ } {}
    ( vec_clear [f] . w key ) ( more_f . w key * 2 n )
    ( vec_clear [i] . w ord ) ( more_i . w ord * 2 n )
    : ( Slice f ) key ( slice_from_vec [f] . w key )
    : ( Slice i ) ord ( slice_from_vec [i] . w ord )
    : V3 up ( v3_neg ( get3 ( slice_from_vec [f] . c par ) P_GX ) )
    : ~ b sorted T
    : ~ i k 0
    ~ < k n {
        : i ba ( vec_at [i] . b ci + * CI k 3 )
        : i bb ( vec_at [i] . b ci + * CI k 4 )
        : f ha ( v3_dot up ( _mid c ba ) )
        : f hb ( v3_dot up ( _mid c bb ) )
        : f h ? ! ( _awake c ba ) hb ? ! ( _awake c bb ) ha ( f_max ha hb )
        ( slice_put [f] key k h )
        ( slice_put [i] ord k k )
        ? & > k 0 < h ( slice_at [f] key - k 1 ) { = sorted F } {}
        = k + k 1
    }
    ? sorted { ^ } {}
    // merging runs of 1, 2, 4, …
    : ~ i from 0
    : ~ i to n
    : ~ i run 1
    ~ < run n {
        : ~ i at 0
        ~ < at n {
            : i mid ( __min_i + at run n )
            : i end ( __min_i + at * 2 run n )
            : ~ i x at
            : ~ i y mid
            : ~ i o at
            ~ < o end {
                : b left ? >= x mid F ? >= y end T <= ( slice_at [f] key ( slice_at [i] ord + from x ) ) ( slice_at [f] key ( slice_at [i] ord + from y ) )
                ? left { ( slice_put [i] ord + to o ( slice_at [i] ord + from x ) ) = x + x 1 } { ( slice_put [i] ord + to o ( slice_at [i] ord + from y ) ) = y + y 1 }
                = o + o 1
            }
            = at end
        }
        : i t from
        = from to
        = to t
        = run * run 2
    }
    ( vec_clear [i] . w ci ) ( vec_clear [f32] . w cf ) ( vec_clear [f] . w cl )
    ( vec_extend [i] . w ci . b ci ) ( vec_extend [f32] . w cf . b cf ) ( vec_extend [f] . w cl . b cl )
    ( vec_clear [i] . b ci ) ( vec_clear [f32] . b cf ) ( vec_clear [f] . b cl )
    = k 0
    ~ < k n {
        : i x ( slice_at [i] ord + from k )
        ( vec_extend_range [i] . b ci . w ci * CI x CI )
        ( vec_extend_range [f32] . b cf . w cf * CF x CF )
        ( vec_extend_range [f] . b cl . w cl * CL x CL )
        = k + k 1
    }
}

@ __min_i i a i b → i { ^ ? < a b a b }

@ slice_move_record ( Slice i ) s i size i from i to → v {
    : ~ i k 0
    ~ < k size { ( slice_put [i] s + * size to k ( slice_at [i] s + * size from k ) ) = k + k 1 }
}

@ _move_record_f ( Slice f ) s i size i from i to → v {
    : ~ i k 0
    ~ < k size { ( slice_put [f] s + * size to k ( slice_at [f] s + * size from k ) ) = k + k 1 }
}

@ _move_record32 ( Slice f32 ) s i size i from i to → v {
    : ~ i k 0
    ~ < k size { ( slice_put [f32] s + * size to k ( slice_at [f32] s + * size from k ) ) = k + k 1 }
}

// How much nearer to each other any two points of shapes a and b, of bodies ba and
// bb, may come in a step.
inline @ __closing Core c i sa i sb i ba i bb f dt → f {
    : ( Slice f ) v ( slice_from_vec [f] . c vel )
    : ( Slice f ) sw ( slice_from_vec [f] . c sw )
    ^ * dt + ( v3_len ( v3_sub ( get3 v * VN bb ) ( get3 v * VN ba ) ) ) + ( slice_at [f] sw + * SWN sa W_SPIN ) ( slice_at [f] sw + * SWN sb W_SPIN )
}

// A place of the contact in the world.
@ contact_place Core c ( Slice i ) ci ( Slice f32 ) cf i p → V3 {
    : Placing a ( shape_now c ( slice_at [i] ci 0 ) )
    ^ ( v3_add . a p ( quat_turned . a q ( f32at3 cf + 14 * 3 p ) ) )
}

@ __event Batch b Core c ( Slice i ) ci ( Slice f32 ) cf i kind → v {
    ( vec_push [i] . b ev kind ) ( vec_push [i] . b ev ( slice_at [i] ci 0 ) ) ( vec_push [i] . b ev ( slice_at [i] ci 1 ) )
    : V3 p ( contact_place c ci cf 0 )
    : V3 n ( f32at3 cf 32 )
    ( vec_push [f] . b evf . p x ) ( vec_push [f] . b evf . p y ) ( vec_push [f] . b evf . p z )
    ( vec_push [f] . b evf . n x ) ( vec_push [f] . b evf . n y ) ( vec_push [f] . b evf . n z )
    ( vec_push [f] . b evf ( f32at cf 30 ) )
}

// Where the shapes of a contact touch now; what the last step pushed with at the
// same places stays. Gives the points; w.num has their places in the world from 24 on,
// their gaps from 20 on; where there are none, how far they are apart at 0.
simd @ meet_contact Core c ( Slice i ) ci ( Slice f32 ) cf f dt Work w → i {
    : i sa ( slice_at [i] ci 0 )
    : i sb ( slice_at [i] ci 1 )
    : i ba ( slice_at [i] ci 3 )
    : i bb ( slice_at [i] ci 4 )
    : i had ( slice_at [i] ci 6 )
    : Placing pa ( shape_now c sa )
    : Placing pb ( shape_now c sb )
    : Rot ra ( rot_of . pa q )
    : V3 t ( rot_tmul ra ( v3_sub . pb p . pa p ) )
    : ~ Quat q ( quat_mul ( quat_conj . pa q ) . pb q )
    ? < . q w 0.0 { = q @ Quat { - 0.0 . q x - 0.0 . q y - 0.0 . q z - 0.0 . q w } } {}
    : Rot r ( rot_of q )
    : b flat >= ( _si c sa S_KIND ) K_MESH
    : f inner ? flat ( _sn c sb N_INNER ) ( f_min ( _sn c sa N_INNER ) ( _sn c sb N_INNER ) )
    : f comes ( __closing c sa sb ba bb dt )
    : f margin + ( f_min 0.02 * 0.5 inner ) ( f_min * 0.5 inner comes )
    : ( Slice f ) nu ( slice_window [f] ( slice_from_vec [f] . w num ) 0 64 )
    // how far any point of b has moved in a's frame since it was measured
    : V3 t0 ( f32at3 cf CF_WAS )
    : Quat q0 @ Quat { ( f32at cf + CF_WAS 3 ) ( f32at cf + CF_WAS 4 ) ( f32at cf + CF_WAS 5 ) ( f32at cf + CF_WAS 6 ) }
    : Quat dq @ Quat { - . q x . q0 x - . q y . q0 y - . q z . q0 z - . q w . q0 w }
    : f moved + ( v3_dist t t0 ) * * 4.0 ( f_min 1.0e3 ( _q c bb Q_OUTER ) ) ( float_sqrt ( quat_dot dq dq ) )
    ? == had 0 {
        ? < + moved margin ( f32at cf CF_FREE ) { ( slice_put [f] nu 0 - ( f32at cf CF_FREE ) moved ) ^ 0 } {}
    } {
        // hardly at all: the same places touch, at gaps a little different
        : f little ( f_min 0.001 * 0.01 inner )
        ? & < moved little < comes * 2.0 little {
            ( f32put3 cf 32 ( rot_mul ra ( f32at3 cf 0 ) ) )
            ( _same_points cf had t r t0 ( rot_of q0 ) pa ra nu )
            ^ had
        } {}
    }
    : Cvx a ? flat ( cvx_triangle . c geo ( geo_triangle . c geo ( _si c sa S_GEO ) ( slice_at [i] ci 2 ) ) ) ( cvx_at c sa )
    : i m ( touch_points a ( cvx_at c sb ) t r ( f32at3 cf 0 ) margin w )
    : ( Slice f ) mf ( slice_from_vec [f] . w mf )
    ( f32put3 cf CF_WAS t )
    ( f32put cf + CF_WAS 3 . q x ) ( f32put cf + CF_WAS 4 . q y ) ( f32put cf + CF_WAS 5 . q z ) ( f32put cf + CF_WAS 6 . q w )
    : V3 n ( get3 mf 0 )
    ( f32put3 cf 0 n )
    ( f32put3 cf 32 ( rot_mul ra n ) )
    ( slice_put [i] ci 6 m )
    ? == m 0 {
        ( f32put3 cf 3 ( v3_zero ) ) ( f32put cf 6 0.0 ) ( f32put3 cf 7 ( v3_zero ) )
        // (what single precision takes off is on the safe side)
        : f free - * 0.999 ( slice_at [f] mf 3 ) 1.0e-5
        ( f32put cf CF_FREE free )
        ( slice_put [f] nu 0 free )
        ^ 0
    } {}
    // the new points take over the pushes of the old ones: first by name, then by place
    : ~ i k 0
    ~ < k m {
        ( set3 nu + 24 * 3 k ( v3_add . pa p ( rot_mul ra ( get3 mf + 4 * 5 k ) ) ) )
        ( slice_put [f] nu k 0.0 )
        ( slice_put [f] nu + 4 k -1.0 )
        = k + k 1
    }
    : ~ i used 0
    = k 0
    ~ < k m {
        : i name # i ( slice_at [f] mf + 8 * 5 k )
        : ~ i o 0
        ~ < o had {
            ? & == name ( slice_at [i] ci + 7 o ) == 0 & used << 1 o {
                ( slice_put [f] nu k ( f32at cf + 10 o ) ) ( slice_put [f] nu + 4 k 1.0 )
                = used | used << 1 o
                break
            } {}
            = o + o 1
        }
        = k + k 1
    }
    : f near ( f_min 4.0e-4 * 0.04 * inner inner )
    = k 0
    ~ < k m {
        ? < ( slice_at [f] nu + 4 k ) 0.0 {
            : ~ f best near
            : ~ i at -1
            : ~ i o 0
            ~ < o had {
                ? == 0 & used << 1 o {
                    : V3 d ( v3_sub ( get3 mf + 4 * 5 k ) ( f32at3 cf + 14 * 3 o ) )
                    ? < ( v3_dot d d ) best { = best ( v3_dot d d ) = at o } {}
                } {}
                = o + o 1
            }
            ? >= at 0 { ( slice_put [f] nu k ( f32at cf + 10 at ) ) = used | used << 1 at } {}
        } {}
        = k + k 1
    }
    = k 0
    ~ < k m {
        ( f32put cf + 10 k ( slice_at [f] nu k ) )
        ( f32put3 cf + 14 * 3 k ( get3 mf + 4 * 5 k ) )
        ( f32put cf + 26 k ( slice_at [f] mf + 7 * 5 k ) )
        ( slice_put [f] nu + 20 k ( slice_at [f] mf + 7 * 5 k ) )
        ( slice_put [i] ci + 7 k # i ( slice_at [f] mf + 8 * 5 k ) )
        = k + k 1
    }
    ^ m
}

// The points of a contact that hardly moved, by how b has moved since: their gaps
// and their places in the world go to `nu`. What cf keeps of them is what
// was measured, so that nothing adds up.
@ _same_points ( Slice f32 ) cf i m V3 t Rot r V3 t0 Rot r0 Placing pa Rot ra ( Slice f ) nu → v {
    : V3 n ( f32at3 cf 0 )
    : ~ i k 0
    ~ < k m {
        : V3 mid ( f32at3 cf + 14 * 3 k )
        : f g ( f32at cf + 26 k )
        : V3 on_a ( v3_mad mid n * -0.5 g )
        : V3 on_b ( v3_mad mid n * 0.5 g )
        : V3 now ( v3_add t ( rot_mul r ( rot_tmul r0 ( v3_sub on_b t0 ) ) ) )
        ( slice_put [f] nu + 20 k ( v3_dot n ( v3_sub now on_a ) ) )
        ( set3 nu + 24 * 3 k ( v3_add . pa p ( rot_mul ra ( v3_scale ( v3_add now on_a ) 0.5 ) ) ) )
        = k + k 1
    }
}

// The radius of shape s where it is touched along n: 0 for one that has edges
// there. (When a wheel rolls, the place that touched the ground goes up, and
// another one is there instead.)
@ __round_at Core c i s V3 n → f {
    : i k ( _si c s S_KIND )
    ? | == k K_BALL == k K_CAPSULE { ^ ( _sn c s 0 ) } {}
    ? == k K_CYLINDER {
        : V3 axis ( quat_turned . ( shape_now c s ) q @ V3 { 0.0 1.0 0.0 } )
        ^ ? < ( float_abs ( v3_dot axis n ) ) 0.24 ( _sn c s 0 ) 0.0
    } {}
    ^ 0.0
}

// How a contact holds its bodies: t1 and t2 along the surface, where its points
// are — the m places from 24 on in `at`, seen from the centre of a; there is
// room for as many from 36 on —, their middle rf, the centre of a from
// that of b, and how much a push at them changes the speed there, with mm, the
// sum of 1/mass, and the inverse inertias ia and ib.
inline @ contact_arms ( Slice f32 ) kf i m V3 n V3 t1 V3 t2 V3 dc V3 rf f mm Sym3 ia Sym3 ib ( Slice f ) at → v {
    ( f32put3 kf 6 dc ) ( f32put3 kf 9 rf )
    // along the surface, at the middle of the points
    : V3 rfb ( v3_add rf dc )
    : V3 a1 ( v3_cross rf t1 )
    : V3 a2 ( v3_cross rf t2 )
    : V3 b1 ( v3_cross rfb t1 )
    : V3 b2 ( v3_cross rfb t2 )
    : V3 ia1 ( sym_mul ia a1 )
    : V3 ib1 ( sym_mul ib b1 )
    : f k11 + mm + ( v3_dot a1 ia1 ) ( v3_dot b1 ib1 )
    : f k12 + ( v3_dot a2 ia1 ) ( v3_dot b2 ib1 )
    : f k22 + mm + ( v3_dot a2 ( sym_mul ia a2 ) ) ( v3_dot b2 ( sym_mul ib b2 ) )
    : f det - * k11 k22 * k12 k12
    : f id ? > det 0.0 / 1.0 det 0.0
    ( f32put kf F_K * k22 id ) ( f32put kf + F_K 1 * - 0.0 k12 id ) ( f32put kf + F_K 2 * k11 id )
    : f kt ( v3_dot n ( sym_mul ( sym_add ia ib ) n ) )
    ( f32put kf F_TWIST ? > kt 0.0 / 1.0 kt 0.0 )
    : V3 cn ( v3_cross dc n )
    : ~ i q F_A
    : ~ i k 0
    ~ < k m {
        : V3 ra ( get3 at + 24 * 3 k )
        : V3 rn ( v3_cross ra n )
        ( set3 at + 36 * 3 k rn )
        ( f32put kf + F_R k . ra x ) ( f32put kf + + F_R 4 k . ra y ) ( f32put kf + + F_R 8 k . ra z )
        ( f32put kf + F_X k . rn x ) ( f32put kf + + F_X 4 k . rn y ) ( f32put kf + + F_X 8 k . rn z )
        = k + k 1
    }
    = k 0
    ~ < k m {
        : V3 rn ( get3 at + 36 * 3 k )
        : V3 xa ( sym_mul ia rn )
        : V3 xb ( sym_mul ib ( v3_add rn cn ) )
        : ~ i l k
        ~ < l m {
            : V3 rl ( get3 at + 36 * 3 l )
            : f x + mm + ( v3_dot xa rl ) ( v3_dot xb ( v3_add rl cn ) )
            ( f32put kf q ? == l k ? > x 0.0 / 1.0 x 0.0 x )
            = q + q 1
            = l + l 1
        }
        = q + q - 4 m
        = k + k 1
    }
}

inline @ contact_rolls ( Slice f32 ) kf Sym3 ia Sym3 ib → v {
    : Sym3 kr ( sym_inverse ( sym_add ia ib ) )
    ( f32put kf F_KROLL . kr xx ) ( f32put kf + F_KROLL 1 . kr xy ) ( f32put kf + F_KROLL 2 . kr xz )
    ( f32put kf + F_KROLL 3 . kr yy ) ( f32put kf + F_KROLL 4 . kr yz ) ( f32put kf + F_KROLL 5 . kr zz )
}

// What the solver needs of a contact of m points. Gives 1 where it may bounce.
simd @ ready_contact Core c ( Slice i ) ci ( Slice f32 ) cf i m b swap Work w ( Slice i ) ki ( Slice f32 ) kf i at → i {
    : i sa ( slice_at [i] ci ? swap 1 0 )
    : i sb ( slice_at [i] ci ? swap 0 1 )
    : i ba ( slice_at [i] ci ? swap 4 3 )
    : i bb ( slice_at [i] ci ? swap 3 4 )
    : f side ? swap -1.0 1.0
    : V3 n ( v3_scale ( f32at3 cf 32 ) side )
    : b da ( _awake c ba )
    : b db ( _awake c bb )
    ( slice_put [i] ki 0 ? | da == KINEMATIC ( _bi c ba B_MOTION ) ( _bi c ba B_SLOT ) 0 )
    ( slice_put [i] ki 1 ? | db == KINEMATIC ( _bi c bb B_MOTION ) ( _bi c bb B_SLOT ) 0 )
    ( slice_put [i] ki 2 m )
    ( slice_put [i] ki 3 ? swap | at << 1 40 at )
    : f ma ? da ( _q c ba Q_INV ) 0.0
    : f mb ? db ( _q c bb Q_INV ) 0.0
    : Sym3 ia ? da ( get6 ( slice_from_vec [f] . c spin ) * 6 ba ) ( sym_zero )
    : Sym3 ib ? db ( get6 ( slice_from_vec [f] . c spin ) * 6 bb ) ( sym_zero )
    : V3 ca ( _mid c ba )
    : V3 dc ( v3_sub ca ( _mid c bb ) )
    : ( Slice f ) nu ( slice_window [f] ( slice_from_vec [f] . w num ) 0 64 )
    : ~ V3 rf ( v3_zero )
    : ~ i k 0
    ~ < k m {
        // (from here on seen from the centre of a)
        : V3 ra ( v3_sub ( get3 nu + 24 * 3 k ) ca )
        ( set3 nu + 24 * 3 k ra )
        = rf ( v3_add rf ra )
        = k + k 1
    }
    = rf ( v3_scale rf / 1.0 # f m )
    : V3 t1 ( v3_basis_x n )
    : V3 t2 ( v3_cross n t1 )
    ( f32put3 kf 0 n ) ( f32put3 kf 3 t1 )
    : f mm + ma mb
    ( contact_arms kf m n t1 t2 dc rf mm ia ib nu )
    ( f32put kf F_MU ( float_sqrt * ( _sn c sa N_FRICTION ) ( _sn c sb N_FRICTION ) ) )
    : f round_a ( __round_at c sa n )
    : f round_b ( __round_at c sb n )
    ( f32put kf F_ROUND round_a ) ( f32put kf + F_ROUND 1 round_b )
    : f roll ( f_max * ( _sn c sa N_ROLL ) round_a * ( _sn c sb N_ROLL ) round_b )
    ( f32put kf F_ROLL roll )
    : V3 fr0 ( f32at3 cf 3 )
    : V3 fr ? ( v3_within fr0 1.0e30 ) ( v3_scale fr0 side ) ( v3_zero )
    ( f32put kf F_T1 ( v3_dot fr t1 ) ) ( f32put kf F_T2 ( v3_dot fr t2 ) ) ( f32put kf F_TW ( sane_push ( f32at cf 6 ) ) )
    ? > roll 0.0 {
        : V3 ro ( f32at3 cf 7 )
        ( f32put3 kf F_RO ? ( v3_within ro 1.0e30 ) ( v3_scale ro side ) ( v3_zero ) )
        ( contact_rolls kf ia ib )
    } {}
    : f e ( f_max ( _sn c sa N_BOUNCE ) ( _sn c sb N_BOUNCE ) )
    ( f32put kf F_BOUNCE e )
    : f pulls - ? db ( _q c bb Q_GRAV ) 0.0 ? da ( _q c ba Q_GRAV ) 0.0
    ( f32put kf F_PULL * pulls ( v3_dot n ( get3 ( slice_from_vec [f] . c par ) P_GX ) ) )
    // the points
    : ( Slice f ) v ( slice_from_vec [f] . c vel )
    : V3 wa ( get3 v + 3 * VN ba )
    : V3 wb ( get3 v + 3 * VN bb )
    : V3 u ( v3_sub ( v3_add ( get3 v * VN bb ) ( v3_cross wb dc ) ) ( get3 v * VN ba ) )
    : V3 dw ( v3_sub wb wa )
    : f un ( v3_dot n u )
    : f inner ( f_min ? >= ( _si c sa S_KIND ) K_MESH 1.0 ( _sn c sa N_INNER ) ? >= ( _si c sb S_KIND ) K_MESH 1.0 ( _sn c sb N_INNER ) )
    // (a single point is a small patch: it does not turn on the spot for ever)
    : f least * 0.05 inner
    = k 0
    ~ < k m {
        : V3 rn ( get3 nu + 36 * 3 k )
        ( f32put kf + F_GAP k ( slice_at [f] nu + 20 k ) )
        ( f32put kf + F_PUSH k ( sane_push ( f32at cf + 10 k ) ) )
        ( f32put kf + F_CAME k + un ( v3_dot dw rn ) )
        ( f32put kf + F_ARM k ( f_max least ( v3_dist ( get3 nu + 24 * 3 k ) rf ) ) )
        = k + k 1
    }
    // What already rests on something is left alone while it is near enough to
    // touching: to push at every micrometre would set a tall stack swaying.
    : f bears + + + ( f32at cf 10 ) ? > m 1 ( f32at cf 11 ) 0.0 ? > m 2 ( f32at cf 12 ) 0.0 ? > m 3 ( f32at cf 13 ) 0.0
    ( f32put kf F_RATE ( _par c P_RATE ) )
    ( f32put kf F_NIGH ? > bears 0.0 ( f_min 0.005 * 0.01 inner ) 0.0 )
    ( f32put kf F_SLOP ( f_min 0.0005 * 0.005 inner ) )
    ^ ? > e 0.0 1 0
}
