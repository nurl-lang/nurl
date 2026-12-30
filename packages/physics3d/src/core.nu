// physics3d/core.nu — what a world is made of, as columns of numbers.
//
// A body, a shape and a joint are numbers in the lists below, a record of fixed
// length each. The threads of a step read all of it at once; only the one that
// runs the step changes it, between the parts they share.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `num.nu`
$ `tree.nu`
$ `convex.nu`
$ `solid.nu`

: i STATIC 0

: i KINEMATIC 1

: i DYNAMIC 2

// Body, whole numbers: motion (-1: a free place), flags, generation, tag, part
// (-1: none), place in its part, first shape, shapes, next in the ring of the
// ones that fell asleep together, joints.
: i BI 10

: i B_MOTION 0

: i B_FLAGS 1

: i B_GEN 2

: i B_TAG 3

: i B_PART 4

: i B_SLOT 5

: i B_SHAPE 6

: i B_SHAPES 7

: i B_RING 8

: i B_JOINTS 9

: i ASLEEP 1

: i BULLET 2

: i RESTLESS 4

// Pose: centre of mass, rotation. Velocity: v, w, how long it has been still.
: i PN 8

: i VN 8

// What a body is like: 1/mass, mass, inertia (6), its inverse (6), centre of
// mass from the origin (3), damping of v and w, share of gravity, distance from
// the centre to the nearest and to the furthest point of its outside, mass asked
// for (0: by density), how much further its tips reach than its nearest outside,
// and what the diagonal of the matrix of a turn adds up to when that is too far for
// contacts to hold the body as they did before it.
: i QN 25

: i Q_INV 0

: i Q_MASS 1

: i Q_I 2

: i Q_IINV 8

: i Q_MID 14

: i Q_DRAG 17

: i Q_SPIN 18

: i Q_GRAV 19

: i Q_INNER 20

: i Q_OUTER 21

: i Q_WANT 22

: i Q_SWING 23

: i Q_FAR 24

// Shape: body (-1: a free place), kind, geometry, next of the body, flags,
// category, mask, group, generation.
: i SI 9

: i S_BODY 0

: i S_KIND 1

: i S_GEO 2

: i S_NEXT 3

: i S_FLAGS 4

: i S_CAT 5

: i S_MASK 6

: i S_GROUP 7

: i S_GEN 8

: i SENSOR 1

// …sizes (3), place from the centre of mass (3), turn (4), friction, bounce,
// roll, density, place from the origin (3), distance to its nearest outside.
: i SN 18

: i N_AT 3

: i N_TURN 6

: i N_FRICTION 10

: i N_BOUNCE 11

: i N_ROLL 12

: i N_DENSITY 13

: i N_HOME 14

: i N_INNER 17

// Contact: shapes a and b, triangle of a, bodies of a and b, flags, points, their
// names (4).
: i CI 11

: i C_TOUCH 1

// …the last normal in a's frame (3), friction along the surface (3), twist,
// rolling (3), push at each point (4), the points in the frame of shape a (12),
// gaps (4), how fast it hit, the sum of the pushes, the normal in the world (3);
// how shape b lay in a's frame when they were measured (3, 4), and where they did
// not touch then, how far they were from it.
: i CF 43

: i CF_WAS 35

: i CF_FREE 42

: i SWN 16

: i W_TRIP 13

: i W_PACE 14

: i W_SPIN 15

// Of each contact that does not touch: how far its shapes may go, by their trips
// added up, before it has to be looked at again; and which they are, a · 2²⁰ + b.
: i CL 2

// Joint: kind (-1: a free place), bodies a and b, flags, generation.
: i JI 6

: i JF 64

: Core {
    SolidGeo geo
    ( Vec i ) bi
    ( Vec f ) pose
    ( Vec f ) vel
    ( Vec f ) prop
    ( Vec f ) spin  // the inverse inertia as the body lies in the world (6)
    ( Vec f ) force  // force and torque for the next step
    ( Vec i ) si
    ( Vec f ) sn
    // where a shape is: place (3), turn (4), the box around it (6), how far any
    // point of it has gone since the beginning at most, how fast any is at most, by
    // its turning alone
    ( Vec f ) sw
    ( Vec f ) sb  // the box a shape is looked for in: wider than it is (6)
    ( Vec i ) ji
    ( Vec f ) jf
    ( Vec Tree ) trees  // what never moves, what may, what is new
    ( Vec i ) tof  // which tree a shape is in; -1: none
    ( Vec i ) fresh  // the shapes of the third
    ( Vec i ) moved  // shapes whose box is new
    ( Vec i ) mark  // …and whether a shape is among them
    ( Vec i ) pairs  // which pairs of shapes are contacts: a table of keys
    ( Vec i ) apart  // pairs of bodies that never touch: the same
    ( Vec i ) awake  // the dynamic bodies that are
    ( Vec i ) kin  // the kinematic ones
    ( Vec i ) free_b
    ( Vec i ) free_s
    ( Vec i ) free_j
    ( Vec i ) zi  // contacts of bodies asleep
    ( Vec f32 ) zf
    ( Vec f ) zl
    ( Vec i ) pi  // contacts on their way to a batch
    ( Vec f32 ) pf
    ( Vec f ) pl
    ( Vec i ) pb  // …which one
    ( Vec i ) po  // …in order of batches, and where each begins
    ( Vec i ) ps
    ( Vec i ) wake  // bodies to wake
    ( Vec i ) ev  // events: kind, shape a, shape b
    ( Vec f ) evf  // …place, normal, speed
    ( Vec i ) root  // room for finding islands
    ( Vec f ) still
    ( Vec i ) tmp
    ( Vec i ) bt  // batches: their two parts, color
    ( Vec i ) lut  // which batch two parts have; -1: none
    ( Vec i ) used  // colors a part is in, a bit each
    ( Vec i ) quick  // bodies that may have gone through something
    ( Vec f ) was  // …and where they were (7)
    ( Vec i ) n
    ( Vec f ) par
}

// Places in `n`.
: i M_REDO 0  // the parts have to be cut anew

: i M_STATIC 1  // the tree of what never moves is out of date

: i M_PAIRS 2  // keys in `pairs`

: i M_APART 3

: i M_STEP 4

: i M_PARTS 5

: i M_BATCHES 6  // the first M_PARTS are the parts' own

: i M_CROSS 8  // contacts between parts when they were cut

: i M_GROWN 9  // boxes changed since the second tree was refitted

: i M_FRESH 10

: i M_BODIES 11

: i M_TOUCH 12

: i M_POINTS 13

: i M_CUT 14  // the step the parts were cut in

: i M_JOINTS 15

: i M_CHUNK 16  // how much of a list one task takes

: i M_SWAPS 17  // contacts between parts now

// Places in `par`.
: i P_GX 0

: i P_DT 3

: i P_BOUNCE 4

: i P_PUSH 5

: i P_SLEEPV 10

: i P_SLEEPT 11

: i P_FAST 12

: i P_RATE 13  // how much of an overlap is taken back in a second

: i P_ROUNDS 15  // extra rounds for contacts; -1: as many as there is time for

@ core_new → Core {
    : Core c @ Core {
        ( solid_geo_new ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] )
        ( vec_new [i] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [Tree] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [f32] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [f32] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
        ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [f] ) ( vec_zeroed [i] 32 ) ( vec_zeroed [f] 32 )
    }
    : ~ i k 0
    ~ < k 3 { ( vec_push [Tree] . c trees ( tree_new ) ) = k + k 1 }
    ( _table_size . c pairs 1024 )
    ( _table_size . c apart 64 )
    ( vec_put [i] . c n M_REDO 1 )
    ^ c
}

inline @ _bi Core c i k i a → i { ^ ( vec_at [i] . c bi + * BI k a ) }

inline @ _body_set Core c i k i a i x → v { ( vec_put [i] . c bi + * BI k a x ) }

inline @ _si Core c i k i a → i { ^ ( vec_at [i] . c si + * SI k a ) }

inline @ _sset Core c i k i a i x → v { ( vec_put [i] . c si + * SI k a x ) }

inline @ _sn Core c i k i a → f { ^ ( vec_at [f] . c sn + * SN k a ) }

inline @ _q Core c i k i a → f { ^ ( vec_at [f] . c prop + * QN k a ) }

inline @ _n Core c i a → i { ^ ( vec_at [i] . c n a ) }

inline @ _nset Core c i a i x → v { ( vec_put [i] . c n a x ) }

inline @ _par Core c i a → f { ^ ( vec_at [f] . c par a ) }

inline @ body_count Core c → i { ^ / ( vec_len [i] . c bi ) BI }

inline @ shape_count Core c → i { ^ / ( vec_len [i] . c si ) SI }

inline @ _mid Core c i k → V3 { ^ ( get3 ( slice_window [f] ( slice_from_vec [f] . c pose ) * PN k PN ) 0 ) }

inline @ _turn Core c i k → Quat { ^ ( get4 ( slice_window [f] ( slice_from_vec [f] . c pose ) * PN k PN ) 3 ) }

inline @ _awake Core c i k → b { ^ & == DYNAMIC ( _bi c k B_MOTION ) == 0 & ASLEEP ( _bi c k B_FLAGS ) }

// ── numbers of handles: a place and how often it was used ──

inline @ handle_of i place i gen → i { ^ | << gen 32 place }

@ body_at Core c i h → i {
    : i k & h 0xFFFFFFFF
    ? & & >= h 0 < k ( body_count c ) >= ( _bi c k B_MOTION ) 0 { ? == >> h 32 ( _bi c k B_GEN ) { ^ k } {} } {}
    ^ -1
}

@ shape_at Core c i h → i {
    : i k & h 0xFFFFFFFF
    ? & & >= h 0 < k ( shape_count c ) >= ( _si c k S_BODY ) 0 { ? == >> h 32 ( _si c k S_GEN ) { ^ k } {} } {}
    ^ -1
}

@ joint_at Core c i h → i {
    : i k & h 0xFFFFFFFF
    ? & & >= h 0 < k / ( vec_len [i] . c ji ) JI >= ( vec_at [i] . c ji * JI k ) 0 { ? == >> h 32 ( vec_at [i] . c ji + * JI k 4 ) { ^ k } {} } {}
    ^ -1
}

// ── a set of whole numbers from 0 up ──

@ _table_size ( Vec i ) t i n → v {
    ( vec_clear [i] t )
    ( vec_reserve [i] t n )
    : ~ i k 0
    ~ < k n { ( vec_push [i] t -1 ) = k + k 1 }
}

inline @ _slot_of ( Slice i ) t i key → i {
    : i m - ( slice_len [i] t ) 1
    : ~ i h & ( mix_bits key ) m
    ~ T {
        : i x ( slice_at [i] t h )
        ? | == x key == x -1 { ^ h } {}
        = h & + h 1 m
    }
    ^ h
}

@ set_has ( Vec i ) t i key → b { : ( Slice i ) s ( slice_from_vec [i] t ) ^ == key ( slice_at [i] s ( _slot_of s key ) ) }

// F where it was there. count[n] counts them; `tmp` is room to work in.
@ set_put ( Vec i ) t ( Vec i ) count ( Vec i ) tmp i n i key → b {
    ? > * 2 ( vec_at [i] count n ) ( vec_len [i] t ) {
        ( vec_clear [i] tmp )
        ~ x t { ? >= x 0 { ( vec_push [i] tmp x ) } {} }
        ( _table_size t * 2 ( vec_len [i] t ) )
        : ( Slice i ) s ( slice_from_vec [i] t )
        ~ x tmp { ( slice_put [i] s ( _slot_of s x ) x ) }
    } {}
    : ( Slice i ) s ( slice_from_vec [i] t )
    : i h ( _slot_of s key )
    ? == key ( slice_at [i] s h ) { ^ F } {}
    ( slice_put [i] s h key )
    ( vec_put [i] count n + 1 ( vec_at [i] count n ) )
    ^ T
}

@ set_drop ( Vec i ) t ( Vec i ) count i n i key → v {
    : ( Slice i ) s ( slice_from_vec [i] t )
    : i m - ( slice_len [i] s ) 1
    : ~ i h ( _slot_of s key )
    ? == key ( slice_at [i] s h ) {} { ^ }
    ( vec_put [i] count n - ( vec_at [i] count n ) 1 )
    // those behind it that would no longer be found move up
    : ~ i j h
    ~ T {
        = j & + j 1 m
        : i x ( slice_at [i] s j )
        ? == x -1 { break } {}
        : i home & ( mix_bits x ) m
        ? >= & - j home m & - j h m { ( slice_put [i] s h x ) = h j } {}
    }
    ( slice_put [i] s h -1 )
}

// 20 bits, 20 bits, 23 bits.
inline @ pair_key i a i b i t → i { ^ | | << a 43 << b 23 t }

inline @ apart_key i a i b → i { ^ ? < a b | << a 31 b | << b 31 a }

// ── shapes in the world ──

@ solid_at Core c i s → Solid {
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    ^ @ Solid { ( _si c s S_KIND ) ( slice_at [f] w 0 ) ( slice_at [f] w 1 ) ( slice_at [f] w 2 ) ( _si c s S_GEO ) }
}

: Placing { V3 p Quat q }

// Where shape s is when its body's centre is at p, turned by q.
inline @ shape_pose Core c i s V3 p Quat q → Placing {
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    ^ @ Placing { ( v3_add p ( quat_turned q ( get3 w N_AT ) ) ) ( quat_mul q ( get4 w N_TURN ) ) }
}

@ shape_box3 Core c i s V3 p Quat q → Box3 { ^ ( shape_box3_at c s ( shape_pose c s p q ) ) }

// Where shape s was when it was last looked at: at the end of the last step.
inline @ shape_now Core c i s → Placing {
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c sw ) * SWN s SWN )
    ^ @ Placing { ( get3 w 0 ) ( get4 w 3 ) }
}

@ shape_box3_at Core c i s Placing at → Box3 {
    : i k ( _si c s S_KIND )
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    : V3 o . at p
    ? == k K_BALL { : V3 r ( v3_all ( slice_at [f] w 0 ) ) ^ @ Box3 { ( v3_sub o r ) ( v3_add o r ) } } {}
    : Rot r ( rot_of . at q )
    ? == k K_CAPSULE {
        : f h ( slice_at [f] w 1 )
        : f a ( slice_at [f] w 0 )
        : V3 e @ V3 { + a * h ( float_abs . . r y x ) + a * h ( float_abs . . r y y ) + a * h ( float_abs . . r y z ) }
        ^ @ Box3 { ( v3_sub o e ) ( v3_add o e ) }
    } {}
    ? == k K_CYLINDER {
        : f h ( slice_at [f] w 1 )
        : f a ( slice_at [f] w 0 )
        : V3 u . r y
        : V3 e @ V3 {
            + * a ( float_sqrt ( f_max 0.0 - 1.0 * . u x . u x ) ) * h ( float_abs . u x )
            + * a ( float_sqrt ( f_max 0.0 - 1.0 * . u y . u y ) ) * h ( float_abs . u y )
            + * a ( float_sqrt ( f_max 0.0 - 1.0 * . u z . u z ) ) * h ( float_abs . u z )
        }
        ^ @ Box3 { ( v3_sub o e ) ( v3_add o e ) }
    } {}
    : ~ V3 h @ V3 { ( slice_at [f] w 0 ) ( slice_at [f] w 1 ) ( slice_at [f] w 2 ) }
    : ~ V3 m o
    ? == k K_BOX {} {
        : Box3 own ( getbox ( slice_from_vec [f] . . c geo num ) * GEO_NUMS ( _si c s S_GEO ) )
        = h ( v3_scale ( v3_sub . own hi . own lo ) 0.5 )
        = m ( v3_add o ( rot_mul r ( v3_scale ( v3_add . own hi . own lo ) 0.5 ) ) )
    }
    : V3 e @ V3 {
        + + * . h x ( float_abs . . r x x ) * . h y ( float_abs . . r y x ) * . h z ( float_abs . . r z x )
        + + * . h x ( float_abs . . r x y ) * . h y ( float_abs . . r y y ) * . h z ( float_abs . . r z y )
        + + * . h x ( float_abs . . r x z ) * . h y ( float_abs . . r y z ) * . h z ( float_abs . . r z z )
    }
    ^ @ Box3 { ( v3_sub m e ) ( v3_add m e ) }
}

// Shape s is where its body at p, turned by q, has it now. Gives its box.
@ place_shape Core c i s V3 p Quat q → Box3 {
    : Placing at ( shape_pose c s p q )
    : Box3 b ( shape_box3_at c s at )
    : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c sw ) * SWN s SWN )
    : Quat was ( get4 w 3 )
    : Quat now . at q
    : Quat d @ Quat { - . now x . was x - . now y . was y - . now z . was z - . now w . was w }
    : f r ( _q c ( _si c s S_BODY ) Q_OUTER )
    ( slice_put [f] w W_TRIP + + ( slice_at [f] w W_TRIP ) ( v3_dist . at p ( get3 w 0 ) ) * * 4.0 r ( float_sqrt ( quat_dot d d ) ) )
    ( set3 w 0 . at p ) ( set4 w 3 now ) ( setbox w 7 b )
    ^ b
}

// The shapes of body k are as fast as it is.
@ pace_shapes Core c i k → v {
    : ( Slice f ) v ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN k VN )
    : f turns * ( v3_len ( get3 v 3 ) ) ( _q c k Q_OUTER )
    : f most + ( v3_len ( get3 v 0 ) ) turns
    : ~ i s ( _bi c k B_SHAPE )
    ~ >= s 0 {
        ( vec_put [f] . c sw + * SWN s W_PACE most )
        ( vec_put [f] . c sw + * SWN s W_SPIN turns )
        = s ( _si c s S_NEXT )
    }
}

// The box a shape is looked for in: room to move about in, and further the way
// it is going.
@ wide_box Box3 b V3 way f inner → Box3 {
    : f m ( f_min 0.1 ( f_max 0.01 * 0.2 inner ) )
    : Box3 w ( box3_wide b m )
    : V3 d ( v3_scale way 2.0 )
    ^ @ Box3 {
        @ V3 { + . . w lo x ( f_min 0.0 . d x ) + . . w lo y ( f_min 0.0 . d y ) + . . w lo z ( f_min 0.0 . d z ) }
        @ V3 { + . . w hi x ( f_max 0.0 . d x ) + . . w hi y ( f_max 0.0 . d y ) + . . w hi z ( f_max 0.0 . d z ) }
    }
}

// Whether two shapes are to touch at all.
@ may_touch Core c i s i t → b {
    : i a ( _si c s S_BODY )
    : i b ( _si c t S_BODY )
    ? | == a b | < a 0 < b 0 { ^ F } {}
    ? | == DYNAMIC ( _bi c a B_MOTION ) == DYNAMIC ( _bi c b B_MOTION ) {} { ^ F }
    : i g ( _si c s S_GROUP )
    ? & != g 0 == g ( _si c t S_GROUP ) { ? < g 0 { ^ F } {} } {
        ? | == 0 & ( _si c s S_CAT ) ( _si c t S_MASK ) == 0 & ( _si c t S_CAT ) ( _si c s S_MASK ) { ^ F } {}
    }
    ? > ( _n c M_APART ) 0 { ? ( set_has . c apart ( apart_key a b ) ) { ^ F } {} } {}
    ^ T
}

// Shape s has a new box: the pairs it is in are looked for in the next step.
@ mark_moved Core c i s → v {
    ? == 0 ( vec_at [i] . c mark s ) { ( vec_put [i] . c mark s 1 ) ( vec_push [i] . c moved s ) } {}
}

// Every contact a body has is gone through again: it was changed from outside.
@ ask_wake Core c i k → v { ( vec_push [i] . c wake k ) }

inline @ f32at ( Slice f32 ) s i k → f { ^ # f ( slice_at [f32] s k ) }

inline @ f32put ( Slice f32 ) s i k f x → v { ( slice_put [f32] s k # f32 x ) }

inline @ f32at3 ( Slice f32 ) s i k → V3 { ^ @ V3 { # f ( slice_at [f32] s k ) # f ( slice_at [f32] s + k 1 ) # f ( slice_at [f32] s + k 2 ) } }

inline @ f32put3 ( Slice f32 ) s i k V3 v → v { ( slice_put [f32] s k # f32 . v x ) ( slice_put [f32] s + k 1 # f32 . v y ) ( slice_put [f32] s + k 2 # f32 . v z ) }

// A push from the last step; nothing for one beyond all measure.
inline @ sane_push f x → f { ^ ? <= ( float_abs x ) 1.0e30 x 0.0 }
