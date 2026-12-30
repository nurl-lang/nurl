// physics3d/joint.nu — what holds two bodies together.
//
// A joint has a frame in each of its bodies: a place and three axes, the same
// ones when it is made. Its x is the axis a hinge turns about, a slider slides
// along, an arm of a ball-and-cone points along and a wheel turns about; a
// wheel's y is the way its spring works. Each kind asks for some of: the places
// to be one (a push), the axes to agree (a turn), and up to eight single rows,
// each of them one direction: a limit, a motor, a spring.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `num.nu`
$ `core.nu`
$ `batch.nu`
$ `solve.nu`

: i J_BALL 1

: i J_FIXED 2

: i J_HINGE 3

: i J_SLIDER 4

: i J_DISTANCE 5

: i J_CONE 6

: i J_WHEEL 7

// In a world: place and turn in a (7), in b (7), measured from the bodies'
// origins; then these; from 32 on what it last pushed with: push (3), turn (3),
// rows (8).
: i O_LO 14

: i O_HI 15

: i O_SPEED 16

: i O_MOST 17

: i O_HERTZ 18

: i O_DAMP 19

: i O_REST 20

: i O_CONE 21

: i O_STEER 22

: i O_LIMITED 23

: i O_DRY 24

: i O_IMP 32

// In a batch: kind, arms from the centres (3, 3), axes in a (9), in b (9), from
// centre to centre (3), then the seven from O_LO on and the rest (11); the pushes
// at 40 (3) and 43 (3); then what a sub-step works out: 46 how far the places are
// apart (3), 49 one over their mass (6), 55 that of the turn (6), 61 the turn (3),
// 64 whether there is a push, 65 a turn (2: only friction), 66 the arms now (6).
: i JR 240

: i JROWS 80

// A row: direction (3), arms (3, 3), one over its mass, then its speed, share and
// memory while softly, the same while not, least, most, push.
: i JW 20

: f CALM 0.01

: Soft { f rate f mass f keep }

@ soft_of f hertz f damp f h → Soft {
    ? > hertz 0.0 {} { ^ @ Soft { 0.0 1.0 0.0 } }
    : f o * PI2 hertz
    : f a1 + * 2.0 damp * h o
    : f a2 * * h o a1
    : f a3 / 1.0 + 1.0 a2
    ^ @ Soft { / o a1 * a2 a3 a3 }
}

@ joints_load Core c Batch b → v {
    : i n / ( vec_len [i] . b jl ) 4
    ( vec_clear [f] . b jr )
    ? == n 0 { ^ } {}
    ( more_f . b jr * JR n )
    : ~ i j 0
    ~ < j n {
        : i id ( vec_at [i] . b jl * 4 j )
        : ( Slice f ) r ( slice_window [f] ( slice_from_vec [f] . b jr ) * JR j JR )
        : ( Slice f ) o ( slice_window [f] ( slice_from_vec [f] . c jf ) * JF id JF )
        : i ba ( vec_at [i] . c ji + * JI id 1 )
        : i bb ( vec_at [i] . c ji + * JI id 2 )
        ( slice_put [f] r 0 # f ( vec_at [i] . c ji * JI id ) )
        : Quat ta ( _turn c ba )
        : Quat tb ( _turn c bb )
        : V3 ma ( get3 ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN ba QN ) Q_MID )
        : V3 mb ( get3 ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN bb QN ) Q_MID )
        ( set3 r 1 ( quat_turned ta ( v3_sub ( get3 o 0 ) ma ) ) )
        ( set3 r 4 ( quat_turned tb ( v3_sub ( get3 o 7 ) mb ) ) )
        : Rot fa ( rot_of ( quat_mul ta ( get4 o 3 ) ) )
        : Rot fb ( rot_of ( quat_mul tb ( get4 o 10 ) ) )
        ( set3 r 7 . fa x ) ( set3 r 10 . fa y ) ( set3 r 13 . fa z )
        ( set3 r 16 . fb x ) ( set3 r 19 . fb y ) ( set3 r 22 . fb z )
        ( set3 r 25 ( v3_sub ( _mid c bb ) ( _mid c ba ) ) )
        : ~ i k 0
        ~ < k 11 { ( slice_put [f] r + 28 k ( slice_at [f] o + O_LO k ) ) = k + k 1 }
        = k 0
        ~ < k 6 { ( slice_put [f] r + 40 k ( sane_push ( slice_at [f] o + O_IMP k ) ) ) = k + k 1 }
        = k 0
        ~ < k 8 { ( slice_put [f] r + + JROWS * JW k 18 ( sane_push ( slice_at [f] o + + O_IMP 6 k ) ) ) = k + k 1 }
        = j + j 1
    }
}

inline @ __p ( Slice f ) r i o → f { ^ ( slice_at [f] r + 14 o ) }

// What a push at the arms ra and rb meets, per direction.
@ __point_mass f m Sym3 ia Sym3 ib V3 ra V3 rb → Sym3 {
    : V3 ex @ V3 { 1.0 0.0 0.0 }
    : V3 ey @ V3 { 0.0 1.0 0.0 }
    : V3 ez @ V3 { 0.0 0.0 1.0 }
    : V3 x ( v3_add ( v3_cross ( sym_mul ia ( v3_cross ra ex ) ) ra ) ( v3_cross ( sym_mul ib ( v3_cross rb ex ) ) rb ) )
    : V3 y ( v3_add ( v3_cross ( sym_mul ia ( v3_cross ra ey ) ) ra ) ( v3_cross ( sym_mul ib ( v3_cross rb ey ) ) rb ) )
    : V3 z ( v3_add ( v3_cross ( sym_mul ia ( v3_cross ra ez ) ) ra ) ( v3_cross ( sym_mul ib ( v3_cross rb ez ) ) rb ) )
    ^ @ Sym3 { + m . x x . x y . x z + m . y y . y z + m . z z }
}

// Row k: along l at the arms aa and ab (l zero: a turn about them).
@ __row ( Slice f ) r i k V3 l V3 aa V3 ab ( Slice f ) a ( Slice f ) c → v {
    : i o + JROWS * JW k
    ( set3 r o l ) ( set3 r + o 3 aa ) ( set3 r + o 6 ab )
    : f m + * ( v3_dot l l ) + ( slice_at [f] a X_INV ) ( slice_at [f] c X_INV )
    + ( v3_dot aa ( sym_mul ( get6 a X_IW ) aa ) ) ( v3_dot ab ( sym_mul ( get6 c X_IW ) ab ) )
    ( slice_put [f] r + o 9 ? > m 0.0 / 1.0 m 0.0 )
}

@ __no_row ( Slice f ) r i k → v {
    ( slice_put [f] r + + JROWS * JW k 9 0.0 )
    ( slice_put [f] r + + JROWS * JW k 18 0.0 )
}

// What row k is to do: speed, share and memory while softly; the same while not.
@ __aim ( Slice f ) r i k f b1 f m1 f k1 f b0 f m0 f k0 f lo f hi → v {
    : ( Slice f ) w ( slice_window [f] r + JROWS * JW k JW )
    ( slice_put [f] w 10 b1 ) ( slice_put [f] w 11 m1 ) ( slice_put [f] w 12 k1 )
    ( slice_put [f] w 13 b0 ) ( slice_put [f] w 14 m0 ) ( slice_put [f] w 15 k0 )
    ( slice_put [f] w 16 lo ) ( slice_put [f] w 17 hi )
    // (a push from before may be more than is allowed now)
    ( slice_put [f] w 18 ( f_clamp ( slice_at [f] w 18 ) lo hi ) )
}

@ __aim_equal ( Slice f ) r i k f gap Soft s → v { ( __aim r k * . s rate gap . s mass . s keep 0.0 1.0 0.0 -1.0e300 1.0e300 ) }

// Not below: `gap` is how much there is left.
@ __aim_stop ( Slice f ) r i k f gap f h Soft s → v {
    ? > gap 0.0 { ( __aim r k / gap h 1.0 0.0 / gap h 1.0 0.0 0.0 1.0e300 ) } {
        ( __aim r k * . s rate gap . s mass . s keep 0.0 1.0 0.0 0.0 1.0e300 )
    }
}

// Limits, motor and spring of one freedom: rows k … k+3, along l or about it.
@ __freedom ( Slice f ) r i k f x V3 l V3 aa V3 ab f h Soft s ( Slice f ) a ( Slice f ) c → v {
    : b limited > ( __p r O_LIMITED ) 0.0
    ? limited {
        ( __row r k l aa ab a c )
        ( __aim_stop r k - x ( __p r O_LO ) h s )
        ( __row r + k 1 ( v3_neg l ) ( v3_neg aa ) ( v3_neg ab ) a c )
        ( __aim_stop r + k 1 - ( __p r O_HI ) x h s )
    } { ( __no_row r k ) ( __no_row r + k 1 ) }
    : f most * h ( __p r O_MOST )
    ? > most 0.0 {
        ( __row r + k 2 l aa ab a c )
        : f v - 0.0 ( __p r O_SPEED )
        ( __aim r + k 2 v 1.0 0.0 v 1.0 0.0 - 0.0 most most )
    } { ( __no_row r + k 2 ) }
    ? > ( __p r O_HERTZ ) 0.0 {
        ( __row r + k 3 l aa ab a c )
        : Soft q ( soft_of ( __p r O_HERTZ ) ( __p r O_DAMP ) h )
        : f v * . q rate - x ( __p r O_REST )
        ( __aim r + k 3 v . q mass . q keep v . q mass . q keep -1.0e300 1.0e300 )
    } { ( __no_row r + k 3 ) }
}

inline @ __now ( Slice f ) s V3 v → V3 {
    ^ ( v3_mad ( v3_mad ( v3_scale ( get3 s X_DR ) . v x ) ( get3 s + X_DR 3 ) . v y ) ( get3 s + X_DR 6 ) . v z )
}

// Where a joint's bodies are now, and so what its rows have to do.
@ __joint_ready ( Slice f ) r ( Slice f ) a ( Slice f ) c f h Soft s → v {
    : i kind # i ( slice_at [f] r 0 )
    : ~ V3 ra ( __now a ( get3 r 1 ) )
    : ~ V3 rb ( __now c ( get3 r 4 ) )
    : V3 dp ( v3_add ( get3 r 25 ) ( v3_sub ( get3 c X_DP ) ( get3 a X_DP ) ) )
    : V3 d ( v3_sub ( v3_add dp rb ) ra )
    : V3 xa ( __now a ( get3 r 7 ) )
    : V3 ya ( __now a ( get3 r 10 ) )
    : V3 za ( __now a ( get3 r 13 ) )
    : V3 xb ( __now c ( get3 r 16 ) )
    : V3 yb ( __now c ( get3 r 19 ) )
    : V3 zero ( v3_zero )
    : Sym3 ia ( get6 a X_IW )
    : Sym3 ib ( get6 c X_IW )
    : b turn | == kind J_FIXED == kind J_SLIDER
    ? turn {
        // Bodies that do not turn against each other may be pushed anywhere: where
        // it turns them least, so that pushing and turning do not undo each other.
        : f ta + + . ia xx . ia yy . ia zz
        : f tb + + . ib xx . ib yy . ib zz
        : V3 p ( v3_lerp ( v3_zero ) dp ? > + ta tb 0.0 / tb + ta tb 0.5 )
        = ra p
        = rb ( v3_sub p dp )
    } {}
    : b push | == kind J_BALL | == kind J_FIXED | == kind J_HINGE == kind J_CONE
    ( slice_put [f] r 64 ? push 1.0 0.0 )
    ( set3 r 66 ra ) ( set3 r 69 rb )
    ? push {
        // The more it carries, by its own weight, the more rounds a correction takes
        // to go through what hangs on it, and the slower it is made.
        : f high / * ( v3_len ( get3 r 40 ) ) + ( slice_at [f] a X_INV ) ( slice_at [f] c X_INV ) * 9.81 h
        ( set3 r 46 ( v3_scale d / 1.0 + 1.0 * CALM high ) )
        ( set6 r 49 ( sym_inverse ( __point_mass + ( slice_at [f] a X_INV ) ( slice_at [f] c X_INV ) ia ib ra rb ) ) )
    } {}
    : f dry * h ( __p r O_DRY )
    ( slice_put [f] r 65 ? turn 1.0 ? > dry 0.0 2.0 0.0 )
    ? | turn > dry 0.0 {
        ( set6 r 55 ( sym_inverse ( sym_add ia ib ) ) )
        : V3 zb ( __now c ( get3 r 22 ) )
        // half the sum of the axes' cross products: the turn from a to b
        ( set3 r 61 ( v3_scale ( v3_add ( v3_cross xa xb ) ( v3_add ( v3_cross ya yb ) ( v3_cross za zb ) ) ) 0.5 ) )
    } {}
    // where b's place is, from the middle of a
    : V3 rd ( v3_add ra d )
    ? == kind J_HINGE {
        : V3 e ( v3_cross xa xb )
        ( __row r 0 zero ya ya a c ) ( __aim_equal r 0 ( v3_dot ya e ) s )
        ( __row r 1 zero za za a c ) ( __aim_equal r 1 ( v3_dot za e ) s )
        ( __freedom r 2 ( angle_of ( v3_dot yb za ) ( v3_dot yb ya ) ) zero xa xa h s a c )
        ^
    } {}
    ? == kind J_SLIDER {
        ( __row r 0 ya ( v3_cross ra ya ) ( v3_cross rb ya ) a c ) ( __aim_equal r 0 ( v3_dot ya d ) s )
        ( __row r 1 za ( v3_cross ra za ) ( v3_cross rb za ) a c ) ( __aim_equal r 1 ( v3_dot za d ) s )
        ( __freedom r 2 ( v3_dot xa d ) xa ( v3_cross ra xa ) ( v3_cross rb xa ) h s a c )
        ^
    } {}
    ? == kind J_DISTANCE {
        : f len ( v3_len d )
        : V3 l ( v3_unit_or d xa )
        : V3 aa ( v3_cross ra l )
        : V3 ab ( v3_cross rb l )
        ? | > ( __p r O_LIMITED ) 0.0 > ( __p r O_HERTZ ) 0.0 { ( __no_row r 0 ) } {
            ( __row r 0 l aa ab a c ) ( __aim_equal r 0 - len ( __p r O_REST ) s )
        }
        ( __freedom r 2 len l aa ab h s a c )
        ^
    } {}
    ? == kind J_CONE {
        : V3 e ( v3_cross xa xb )
        : f se ( v3_len e )
        : V3 u ? > se 1.0e-9 ( v3_scale e / 1.0 se ) ya
        : f swing ( angle_of se ( v3_dot xa xb ) )
        ( __row r 0 zero ( v3_neg u ) ( v3_neg u ) a c )
        ( __aim_stop r 0 - ( __p r O_CONE ) swing h s )
        ? > ( __p r O_LIMITED ) 0.0 {
            // b's y, swung back by the way its x has swung
            : Quat back ( quat_unit @ Quat { - 0.0 . e x - 0.0 . e y - 0.0 . e z + 1.0 ( v3_dot xa xb ) } )
            : V3 y ( quat_turned back yb )
            : f x ( angle_of ( v3_dot y za ) ( v3_dot y ya ) )
            : V3 t ( v3_unit_or ( v3_add xa xb ) xa )
            ( __row r 1 zero t t a c ) ( __aim_stop r 1 - x ( __p r O_LO ) h s )
            ( __row r 2 zero ( v3_neg t ) ( v3_neg t ) a c ) ( __aim_stop r 2 - ( __p r O_HI ) x h s )
        } { ( __no_row r 1 ) ( __no_row r 2 ) }
        ^
    } {}
    ? == kind J_WHEEL {
        : V2 st ( cos_sin ( __p r O_STEER ) )
        : V3 ax ( v3_mad ( v3_scale xa . st x ) za - 0.0 . st y )
        : V3 e ( v3_cross ax xb )
        ( __row r 0 xa ( v3_cross rd xa ) ( v3_cross rb xa ) a c ) ( __aim_equal r 0 ( v3_dot xa d ) s )
        ( __row r 1 za ( v3_cross rd za ) ( v3_cross rb za ) a c ) ( __aim_equal r 1 ( v3_dot za d ) s )
        : V3 ez ( v3_cross ax ya )
        ( __row r 6 zero ya ya a c ) ( __aim_equal r 6 ( v3_dot ya e ) s )
        ( __row r 7 zero ez ez a c ) ( __aim_equal r 7 ( v3_dot ez e ) s )
        // the spring has rows 2, 3 and 5; the motor turns the wheel, not the spring
        : f x ( v3_dot ya d )
        ( __freedom r 2 x ya ( v3_cross rd ya ) ( v3_cross rb ya ) h s a c )
        : f most * h ( __p r O_MOST )
        ? > most 0.0 {
            ( __row r 4 zero ax ax a c )
            : f v - 0.0 ( __p r O_SPEED )
            ( __aim r 4 v 1.0 0.0 v 1.0 0.0 - 0.0 most most )
        } {}
    } {}
}

// What the joint pushes with turns with its bodies. (Else the pull that keeps a
// pendulum on its circle points a little ahead and makes it faster.)
@ __joint_turn ( Slice f ) r ( Slice f ) a ( Slice f ) c f h → v {
    : b da > ( slice_at [f] a X_INV ) 0.0
    : b db > ( slice_at [f] c X_INV ) 0.0
    : V3 w ? & da db ( v3_scale ( v3_add ( get3 a X_W ) ( get3 c X_W ) ) * 0.5 h ) ( v3_scale ? da ( get3 a X_W ) ( get3 c X_W ) h )
    : Quat q ( quat_spun ( quat_one ) w )
    ( set3 r 40 ( quat_turned q ( get3 r 40 ) ) )
    ( set3 r 43 ( quat_turned q ( get3 r 43 ) ) )
}

inline @ __w ( Slice f ) r i k i a → f { ^ ( slice_at [f] r + + JROWS * JW k a ) }

@ __joint_solve ( Slice f ) r ( Slice f ) a ( Slice f ) c f h Soft s b soft → v {
    : ~ i k 0
    ~ < k 8 {
        : ( Slice f ) w ( slice_window [f] r + JROWS * JW k JW )
        : f m ( slice_at [f] w 9 )
        ? > m 0.0 {
            : V3 l ( get3 w 0 )
            : V3 aa ( get3 w 3 )
            : V3 ab ( get3 w 6 )
            : f v - + ( v3_dot l ( v3_sub ( get3 c 0 ) ( get3 a 0 ) ) ) ( v3_dot ab ( get3 c X_W ) ) ( v3_dot aa ( get3 a X_W ) )
            : f was ( slice_at [f] w 18 )
            : i q ? soft 10 13
            : f d - - 0.0 * * m ( slice_at [f] w + q 1 ) + v ( slice_at [f] w q ) * ( slice_at [f] w + q 2 ) was
            : f now ( f_clamp + was d ( slice_at [f] w 16 ) ( slice_at [f] w 17 ) )
            ( slice_put [f] w 18 now )
            : f e - now was
            : V3 p ( v3_scale l e )
            ( _pull a p ( v3_scale aa e ) -1.0 )
            ( _pull c p ( v3_scale ab e ) 1.0 )
        } {}
        = k + k 1
    }
    : f turn ( slice_at [f] r 65 )
    ? > turn 0.0 {
        : V3 dw ( v3_sub ( get3 c X_W ) ( get3 a X_W ) )
        : b hold == turn 1.0
        : V3 aim ? & hold soft ( v3_mad dw ( get3 r 61 ) . s rate ) dw
        : V3 was ( get3 r 43 )
        : ~ V3 now ( v3_mad was ( sym_mul ( get6 r 55 ) aim ) ? & hold soft - 0.0 . s mass -1.0 )
        ? hold { ? soft { = now ( v3_mad now was - 0.0 . s keep ) } {} } {
            : f most * h ( __p r O_DRY )
            : f x ( v3_len now )
            ? > x most { = now ( v3_scale now / most x ) } {}
        }
        ( set3 r 43 now )
        : V3 e ( v3_sub now was )
        ( _pull a ( v3_zero ) e -1.0 )
        ( _pull c ( v3_zero ) e 1.0 )
    } {}
    ? > ( slice_at [f] r 64 ) 0.0 {
        : V3 ra ( get3 r 66 )
        : V3 rb ( get3 r 69 )
        : V3 v ( v3_sub ( v3_add ( get3 c 0 ) ( v3_cross ( get3 c X_W ) rb ) ) ( v3_add ( get3 a 0 ) ( v3_cross ( get3 a X_W ) ra ) ) )
        : V3 aim ? soft ( v3_mad v ( get3 r 46 ) . s rate ) v
        : V3 was ( get3 r 40 )
        : ~ V3 e ( v3_scale ( sym_mul ( get6 r 49 ) aim ) ? soft - 0.0 . s mass -1.0 )
        ? soft { = e ( v3_mad e was - 0.0 . s keep ) } {}
        ( set3 r 40 ( v3_add was e ) )
        ( _pull a e ( v3_cross ra e ) -1.0 )
        ( _pull c e ( v3_cross rb e ) 1.0 )
    } {}
}

@ __joint_again ( Slice f ) r ( Slice f ) a ( Slice f ) c → v {
    : ~ V3 p ( v3_zero )
    : ~ V3 ma ( v3_zero )
    : ~ V3 mb ( v3_zero )
    ? > ( slice_at [f] r 64 ) 0.0 {
        = p ( get3 r 40 )
        = ma ( v3_cross ( get3 r 66 ) p )
        = mb ( v3_cross ( get3 r 69 ) p )
    } {}
    ? > ( slice_at [f] r 65 ) 0.0 { = ma ( v3_add ma ( get3 r 43 ) ) = mb ( v3_add mb ( get3 r 43 ) ) } {}
    : ~ i k 0
    ~ < k 8 {
        : ( Slice f ) w ( slice_window [f] r + JROWS * JW k JW )
        : f x ( slice_at [f] w 18 )
        ? & > ( slice_at [f] w 9 ) 0.0 != x 0.0 {
            = p ( v3_mad p ( get3 w 0 ) x )
            = ma ( v3_mad ma ( get3 w 3 ) x )
            = mb ( v3_mad mb ( get3 w 6 ) x )
        } {}
        = k + k 1
    }
    ( _pull_later a p ma -1.0 )
    ( _pull_later c p mb 1.0 )
}

// `what` 0: ready them and push as before, 1: solve softly, 2: the bodies have
// moved: ready them again and solve, 3: solve, 4: push as much in the next
// sub-step.
@ joints_do Batch b ( Slice f ) as ( Slice f ) bs f h Soft s i what b back → v {
    : i n / ( vec_len [i] . b jl ) 4
    : i way ? back -1 1
    : ~ i j ? back - n 1 0
    ~ & >= j 0 < j n {
        : ( Slice i ) l ( slice_window [i] ( slice_from_vec [i] . b jl ) * 4 j 4 )
        : ( Slice f ) r ( slice_window [f] ( slice_from_vec [f] . b jr ) * JR j JR )
        : b swap == 1 ( slice_at [i] l 3 )
        : ( Slice f ) a ( slice_window [f] ? swap bs as * BS ( slice_at [i] l 1 ) BS )
        : ( Slice f ) c ( slice_window [f] ? swap as bs * BS ( slice_at [i] l 2 ) BS )
        ? == what 2 { ( __joint_turn r a c h ) } {}
        ? | == what 0 == what 2 { ( __joint_ready r a c h s ) } {}
        ? | == what 0 == what 4 {} { ( __joint_solve r a c h s == what 1 ) }
        ? | == what 0 == what 4 { ( __joint_again r a c ) } {}
        = j + j way
    }
}

// Back into the world: only the thread of the step does this.
@ joints_save Core c Batch b → v {
    : i n / ( vec_len [i] . b jl ) 4
    ? != ( vec_len [f] . b jr ) * JR n { ^ } {}
    : ~ i j 0
    ~ < j n {
        : ( Slice f ) r ( slice_window [f] ( slice_from_vec [f] . b jr ) * JR j JR )
        : ( Slice f ) o ( slice_window [f] ( slice_from_vec [f] . c jf ) * JF ( vec_at [i] . b jl * 4 j ) JF )
        ( set3 o O_IMP ( get3 r 40 ) ) ( set3 o + O_IMP 3 ( get3 r 43 ) )
        : ~ i k 0
        ~ < k 8 { ( slice_put [f] o + + O_IMP 6 k ( __w r k 18 ) ) = k + k 1 }
        = j + j 1
    }
}
