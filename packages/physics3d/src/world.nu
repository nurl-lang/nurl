// physics3d/world.nu — a world of bodies: making it, changing it, asking it.
//
//   : ~ Physics w ( phys_new ( phys_opts ) )
//   : !i String floor ( phys_put w ( body_spec STATIC ( v3 0.0 -0.5 0.0 ) ) ( solid_box ( v3 50.0 0.5 50.0 ) ) ( matter 1000.0 0.6 0.0 ) )
//   : !i String crate ( phys_put w ( body_spec DYNAMIC ( v3 0.0 3.0 0.0 ) ) ( solid_box ( v3_all 0.5 ) ) ( matter 500.0 0.6 0.1 ) )
//   ( phys_step w 0.016666666666666666 )
//
// Metres, kilograms, seconds, radians; +Y up. What cannot be is refused when it
// is put in, with the reason. A handle of something that was removed is no longer
// anything: what is asked of it changes nothing and answers with zeros.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/arc.nu`
$ `num.nu`
$ `solid.nu`
$ `tree.nu`
$ `convex.nu`
$ `core.nu`
$ `batch.nu`
$ `solve.nu`
$ `joint.nu`
$ `step.nu`

: Physics {
    ( RwLocked Core ) core
    Crew crew
    Work work
    i threads
    i substeps
}

// `substeps`: how many a step has; `threads`: how many work on it; `rounds`: how
// often more than once each contact is solved in a sub-step (-1: as often as there
// is time for: 2 in a small world, 0 in a large one); `push_out`: how fast bodies
// that are inside each other are parted at most, m/s; `bounce_from`: slower than
// this nothing bounces; `still`, `still_for`: a body slower than this for that
// long falls asleep (0 seconds: never); `fastest`: no body is faster.
: PhysicsOpts { V3 gravity i substeps i threads i rounds f push_out f bounce_from f still f still_for f fastest }

@ phys_opts → PhysicsOpts { ^ @ PhysicsOpts { @ V3 { 0.0 -9.81 0.0 } 4 1 -1 3.0 1.0 0.05 0.5 4000.0 } }

@ phys_new PhysicsOpts o → Physics {
    : Core c ( core_new )
    : ( Slice f ) p ( slice_from_vec [f] . c par )
    ( set3 p P_GX ? ( v3_within . o gravity 1.0e6 ) . o gravity ( v3_zero ) )
    ( slice_put [f] p P_BOUNCE ( __sane . o bounce_from 1.0e-3 1.0e6 1.0 ) )
    ( slice_put [f] p P_PUSH ( __sane . o push_out 0.0 1.0e6 3.0 ) )
    ( slice_put [f] p P_ROUNDS ( f_clamp # f . o rounds -1.0 100.0 ) )
    ( slice_put [f] p P_SLEEPV ( __sane . o still 0.0 1.0e6 0.05 ) )
    ( slice_put [f] p P_SLEEPT ( __sane . o still_for 0.0 1.0e9 0.5 ) )
    ( slice_put [f] p P_FAST ( __sane . o fastest 1.0 1.0e6 4000.0 ) )
    : ( RwLocked Core ) core ( rw_new [Core] c )
    : i threads # i ( f_clamp # f . o threads 1.0 256.0 )
    : i subs # i ( f_clamp # f . o substeps 1.0 256.0 )
    ^ @ Physics { core ( crew_new ( arc_new [Hub] ( hub_new ( RwLocked_share [Core] core ) 1 1 ) ) threads ) ( work_new ) threads subs }
}

@ __sane f x f lo f hi f other → f { ^ ? & >= x lo <= x hi x other }

@ __refuse s why → !i String { ^ @ !i String { F ( string_from why ) } }

// One step of dt seconds. Nothing where dt is not above 0 and at most 1.
@ phys_step inout Physics w f dt → v {
    ? & > dt 1.0e-6 <= dt 1.0 {} { ^ }
    : i need ( step_parts_needed . w core )
    : i have ( vec_len [( Locked Room )] . ( arc_get [Hub] . . w crew hub ) parts )
    ? > need have {
        // room for more: the contacts move out of the old rooms first
        {
            : ( WGuard Core ) g ( rw_write [Core] . w core )
            ( _all_out ( wguard_get [Core] g ) ( arc_get [Hub] . . w crew hub ) )
        }
        = . w crew ( crew_new ( arc_new [Hub] ( hub_new ( RwLocked_share [Core] . w core ) need ( batches_for need ) ) ) . w threads )
    } {}
    ( step_run ( arc_get [Hub] . . w crew hub ) dt . w substeps . w work )
}

// ── geometry ──

// The hull around some points, as geometry for `solid_hull`.
@ phys_hull Physics w ( Vec V3 ) pts → !i String {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    ^ ( geo_add_hull . ( wguard_get [Core] g ) geo pts )
}

// Triangles for `solid_mesh`, three corners each, counter-clockwise from the
// front. `both`: they stop what comes from behind too.
@ phys_mesh Physics w ( Vec V3 ) pts ( Vec i ) idx b both → !i String {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    ^ ( geo_add_mesh . ( wguard_get [Core] g ) geo pts idx both )
}

// nx × nz heights for `solid_field`, x running fastest, `step` apart.
@ phys_field Physics w i nx i nz V2 step ( Vec f ) heights → !i String {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    ^ ( geo_add_field . ( wguard_get [Core] g ) geo nx nz step heights )
}

// ── bodies ──

// `drag`, `spin_drag`: shares of speed lost a second; `gravity`: times that of
// the world; `mass`: 0 for what the solids' density makes; `bullet`: swept against
// everything, not only against what stands; `tag`: the caller's own.
: BodySpec { i motion V3 at Quat turn V3 speed V3 spin f drag f spin_drag f gravity f mass b bullet b sleeps i tag }

@ body_spec i motion V3 at → BodySpec { ^ @ BodySpec { motion at ( quat_one ) ( v3_zero ) ( v3_zero ) 0.0 0.0 1.0 0.0 F T 0 } }

@ __spec_problem BodySpec s → s {
    ? | < . s motion STATIC > . s motion DYNAMIC { ^ `a body is STATIC, KINEMATIC or DYNAMIC` } {}
    ? ( v3_within . s at 1.0e7 ) {} { ^ `the place of a body is not a number, or further than 10 000 km away` }
    : f q ( quat_dot . s turn . s turn )
    ? & > q 0.5 < q 2.0 {} { ^ `the turn of a body is not a unit quaternion` }
    ? ( v3_within . s speed 1.0e6 ) {} { ^ `the speed of a body is not a number, or above 1000 km/s` }
    ? ( v3_within . s spin 1.0e6 ) {} { ^ `the spin of a body is not a number, or above a million radians a second` }
    ? & & >= . s drag 0.0 <= . s drag 1.0e6 & >= . s spin_drag 0.0 <= . s spin_drag 1.0e6 {} { ^ `the drag of a body is between 0 and a million` }
    ? <= ( float_abs . s gravity ) 1.0e6 {} { ^ `the share of gravity of a body is not a number, or above a million` }
    ? & >= . s mass 0.0 <= . s mass 1.0e15 {} { ^ `the mass of a body is between 0 and 1e15 kg` }
    ^ ``
}

@ phys_body Physics w BodySpec s → !i String {
    : s bad ( __spec_problem s )
    ? > ( nurl_str_len bad ) 0 { ^ ( __refuse bad ) } {}
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : ~ i k ( body_count c )
    ?? ( vec_pop [i] . c free_b ) {
        T x → { = k x }
        F → {
            ? >= k 2000000000 { ^ ( __refuse `two thousand million bodies` ) } {}
            ( more_i . c bi BI ) ( more_f . c pose PN ) ( more_f . c vel VN ) ( more_f . c prop QN ) ( more_f . c spin 6 ) ( more_f . c force 6 )
        }
    }
    : ( Slice i ) bi ( slice_window [i] ( slice_from_vec [i] . c bi ) * BI k BI )
    ( slice_put [i] bi B_MOTION . s motion )
    ( slice_put [i] bi B_FLAGS | ? . s bullet BULLET 0 ? . s sleeps 0 RESTLESS )
    ( slice_put [i] bi B_TAG . s tag )
    ( slice_put [i] bi B_PART -1 ) ( slice_put [i] bi B_SLOT 0 ) ( slice_put [i] bi B_SHAPE -1 ) ( slice_put [i] bi B_SHAPES 0 ) ( slice_put [i] bi B_RING k ) ( slice_put [i] bi B_JOINTS 0 )
    : Quat q ( quat_unit . s turn )
    : ( Slice f ) ps ( slice_window [f] ( slice_from_vec [f] . c pose ) * PN k PN )
    ( set3 ps 0 . s at ) ( set4 ps 3 q )
    : ( Slice f ) v ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN k VN )
    ( set3 v 0 ? == . s motion STATIC ( v3_zero ) . s speed ) ( set3 v 3 ? == . s motion STATIC ( v3_zero ) . s spin )
    ( slice_put [f] v 6 0.0 )
    : ( Slice f ) pr ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN k QN )
    : ~ i j 0
    ~ < j QN { ( slice_put [f] pr j 0.0 ) = j + j 1 }
    ( slice_put [f] pr Q_DRAG . s drag ) ( slice_put [f] pr Q_SPIN . s spin_drag ) ( slice_put [f] pr Q_GRAV . s gravity ) ( slice_put [f] pr Q_WANT . s mass )
    ( setbox ( slice_from_vec [f] . c force ) * 6 k @ Box3 { ( v3_zero ) ( v3_zero ) } )
    ( __weigh c k )
    ? == . s motion DYNAMIC { ( _nset c M_BODIES + 1 ( _n c M_BODIES ) ) } {}
    ? == . s motion STATIC {} { ( _nset c M_REDO 1 ) }
    ^ @ !i String { T ( handle_of k ( slice_at [i] bi B_GEN ) ) }
}

// Mass, centre and inertia of body k from its shapes. Its origin stays.
@ __weigh Core c i k → v {
    : ( Slice f ) pr ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN k QN )
    : ( Slice f ) ps ( slice_window [f] ( slice_from_vec [f] . c pose ) * PN k PN )
    : ( Slice f ) all ( slice_from_vec [f] . c sn )
    : Quat q ( get4 ps 3 )
    : V3 origin ( v3_sub ( get3 ps 0 ) ( quat_turned q ( get3 pr Q_MID ) ) )
    : ~ f mass 0.0
    : ~ V3 mid ( v3_zero )
    : ~ i s ( _bi c k B_SHAPE )
    ~ >= s 0 {
        : ( Slice f ) n ( slice_window [f] all * SN s SN )
        ? == 0 & SENSOR ( _si c s S_FLAGS ) {
            : Bulk b ( solid_bulk . c geo ( solid_at c s ) )
            : f m * . b volume ( slice_at [f] n N_DENSITY )
            = mid ( v3_mad mid ( v3_add ( get3 n N_HOME ) ( quat_turned ( get4 n N_TURN ) . b mid ) ) m )
            = mass + mass m
        } {}
        = s ( _si c s S_NEXT )
    }
    = mid ? > mass 0.0 ( v3_scale mid / 1.0 mass ) ( v3_zero )
    : ~ Sym3 in ( sym_zero )
    : ~ f inner 1.0e300
    : ~ f outer 0.0
    : ~ f tips 0.0
    = s ( _bi c k B_SHAPE )
    ~ >= s 0 {
        : ( Slice f ) n ( slice_window [f] all * SN s SN )
        : Solid fo ( solid_at c s )
        : V3 at ( v3_sub ( get3 n N_HOME ) mid )
        ( set3 n N_AT at )
        ? == 0 & SENSOR ( _si c s S_FLAGS ) {
            : Bulk b ( solid_bulk . c geo fo )
            : f m * . b volume ( slice_at [f] n N_DENSITY )
            : V3 d ( v3_add at ( quat_turned ( get4 n N_TURN ) . b mid ) )
            = in ( sym_add in ( sym_add ( sym_scale ( sym_turned . b inertia ( rot_of ( get4 n N_TURN ) ) ) ( slice_at [f] n N_DENSITY ) ) ( sym_steiner m d ) ) )
            = inner ( f_min inner ( slice_at [f] n N_INNER ) )
        } {}
        : Box3 b ( solid_box3 . c geo fo )
        : V3 far ( v3_max ( v3_neg . b lo ) . b hi )
        = outer ( f_max outer + ( v3_len at ) ( v3_len far ) )
        = tips ( f_max tips + ( v3_len at ) ? == . fo kind K_BALL . fo a ? == . fo kind K_CAPSULE + . fo a . fo b ( v3_len far ) )
        = s ( _si c s S_NEXT )
    }
    : f want ( slice_at [f] pr Q_WANT )
    ? > mass 0.0 {
        ? > want 0.0 { = in ( sym_scale in / want mass ) = mass want } {}
    } {
        // nothing in it: a kilogram, as a ball of ten centimetres
        = mass ? > want 0.0 want 1.0
        : f i0 * 0.004 mass
        = in ( sym_diag i0 i0 i0 )
    }
    : b dyn == DYNAMIC ( _bi c k B_MOTION )
    ( slice_put [f] pr Q_INV ? dyn / 1.0 mass 0.0 )
    ( slice_put [f] pr Q_MASS mass )
    ( set6 pr Q_I in )
    : Sym3 inv ? dyn ( sym_inverse in ) ( sym_zero )
    ( set6 pr Q_IINV inv )
    // A tenth of a radian for a cube, and the less the longer or flatter: what turns
    // a rod over must not set it spinning about its axis. A ball is the same however
    // it turns.
    : f even / 9.0 * + + . in xx . in yy . in zz + + . inv xx . inv yy . inv zz
    ( slice_put [f] pr Q_FAR ? <= tips ? < inner 1.0e299 inner 0.0 -10.0 - 3.0 * 0.01 ( f_min 1.0 * even even ) )
    ( set3 pr Q_MID mid )
    ( slice_put [f] pr Q_INNER ? < inner 1.0e299 inner 0.05 )
    ( slice_put [f] pr Q_OUTER outer )
    ( slice_put [f] pr Q_SWING ( f_max 0.0 - tips ( slice_at [f] pr Q_INNER ) ) )
    ( set3 ps 0 ( v3_add origin ( quat_turned q mid ) ) )
    ( set6 ( slice_from_vec [f] . c spin ) * 6 k ( sym_turned inv ( rot_of q ) ) )
}

// Whom a shape touches: those of its `mask` whose mask has its category, and
// what is in one group with it always (group above 0) or never (below).
// `sensor`: it is told what comes into it and stops nothing.
: Touches { i category i mask i group b sensor }

@ touches_all → Touches { ^ @ Touches { 1 -1 0 F } }

// One more solid on a body, `at` and `turn` from the body's origin. Several of
// them make a compound.
@ body_add_at Physics w i body Solid fo Matter m V3 at Quat turn Touches to → !i String {
    : s bad ( matter_problem m )
    ? > ( nurl_str_len bad ) 0 { ^ ( __refuse bad ) } {}
    ? ( v3_within at 1.0e5 ) {} { ^ ( __refuse `the place of a solid on its body is not a number, or further than 100 km away` ) }
    : f qq ( quat_dot turn turn )
    ? & > qq 0.5 < qq 2.0 {} { ^ ( __refuse `the turn of a solid is not a unit quaternion` ) }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ ( __refuse `there is no such body` ) } {}
    : s wrong ( solid_problem . c geo fo )
    ? > ( nurl_str_len wrong ) 0 { ^ ( __refuse wrong ) } {}
    : i motion ( _bi c k B_MOTION )
    ? & ( solid_flat fo ) == motion DYNAMIC { ^ ( __refuse `a mesh or a field has no inside and cannot be DYNAMIC: use a hull, or several solids` ) } {}
    : ~ i s ( shape_count c )
    ?? ( vec_pop [i] . c free_s ) {
        T x → { = s x }
        F → {
            ? >= s 1048575 { ^ ( __refuse `a world holds a million shapes` ) } {}
            ( more_i . c si SI ) ( more_f . c sn SN ) ( more_f . c sb 6 ) ( more_f . c sw SWN ) ( vec_push [i] . c mark 0 ) ( vec_push [i] . c tof -1 )
        }
    }
    : ( Slice i ) si ( slice_window [i] ( slice_from_vec [i] . c si ) * SI s SI )
    ( slice_put [i] si S_BODY k ) ( slice_put [i] si S_KIND . fo kind ) ( slice_put [i] si S_GEO . fo geo )
    ( slice_put [i] si S_NEXT ( _bi c k B_SHAPE ) )
    ( slice_put [i] si S_FLAGS ? . to sensor SENSOR 0 )
    ( slice_put [i] si S_CAT . to category ) ( slice_put [i] si S_MASK . to mask ) ( slice_put [i] si S_GROUP . to group )
    : ( Slice f ) sn ( slice_window [f] ( slice_from_vec [f] . c sn ) * SN s SN )
    ( slice_put [f] sn 0 . fo a ) ( slice_put [f] sn 1 . fo b ) ( slice_put [f] sn 2 . fo c )
    ( set4 sn N_TURN ( quat_unit turn ) )
    ( slice_put [f] sn N_FRICTION . m friction ) ( slice_put [f] sn N_BOUNCE . m bounce ) ( slice_put [f] sn N_ROLL . m roll ) ( slice_put [f] sn N_DENSITY . m density )
    ( set3 sn N_HOME at )
    ( slice_put [f] sn N_INNER ? ( solid_flat fo ) 1.0 ( solid_inner . c geo fo ) )
    ( _body_set c k B_SHAPE s ) ( _body_set c k B_SHAPES + 1 ( _bi c k B_SHAPES ) )
    ( __weigh c k )
    ( vec_put [i] . c tof s ? == motion STATIC 0 2 )
    ? == motion STATIC { ( _nset c M_STATIC 1 ) } { ( vec_push [i] . c fresh s ) ( _nset c M_FRESH 1 ) }
    ( _reshape c k )
    ( pace_shapes c k )
    ( ask_wake c k )
    ^ @ !i String { T ( handle_of s ( slice_at [i] si S_GEN ) ) }
}

@ body_add Physics w i body Solid fo Matter m → !i String { ^ ( body_add_at w body fo m ( v3_zero ) ( quat_one ) ( touches_all ) ) }

// A body and its solid at once.
@ phys_put Physics w BodySpec s Solid fo Matter m → !i String {
    ?? ( phys_body w s ) {
        F e → { ^ @ !i String { F e } }
        T h → {
            ?? ( body_add w h fo m ) {
                T _ → { ^ @ !i String { T h } }
                F e → { ( body_remove w h ) ^ @ !i String { F e } }
            }
        }
    }
}

// New boxes for the shapes of body k: it is somewhere else than it was.
@ _reshape Core c i k → v {
    : V3 p ( _mid c k )
    : Quat q ( _turn c k )
    : b stands == STATIC ( _bi c k B_MOTION )
    : ~ i s ( _bi c k B_SHAPE )
    ~ >= s 0 {
        : Box3 b ( place_shape c s p q )
        ( _set_box c s ? stands ( box3_wide b 0.01 ) ( wide_box b ( v3_zero ) ( _sn c s N_INNER ) ) )
        = s ( _si c s S_NEXT )
    }
    ? stands { ( _nset c M_STATIC 1 ) } {}
}

// Whatever sleeps against body k wakes up.
@ _stir Core c i k → v {
    ( ask_wake c k )
    : i n / ( vec_len [i] . c zi ) CI
    : ~ i j 0
    ~ < j n {
        : i a ( vec_at [i] . c zi + * CI j 3 )
        : i b ( vec_at [i] . c zi + * CI j 4 )
        ? == a k { ( ask_wake c b ) } {}
        ? == b k { ( ask_wake c a ) } {}
        = j + j 1
    }
    = j 0
    ~ < j / ( vec_len [i] . c ji ) JI {
        : ( Slice i ) x ( slice_window [i] ( slice_from_vec [i] . c ji ) * JI j JI )
        ? & >= ( slice_at [i] x 0 ) 0 | == ( slice_at [i] x 1 ) k == ( slice_at [i] x 2 ) k { ( ask_wake c ( slice_at [i] x 1 ) ) ( ask_wake c ( slice_at [i] x 2 ) ) } {}
        = j + j 1
    }
}

// The body, its solids and its joints are gone.
@ body_remove Physics w i body → v {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ } {}
    ( _stir c k )
    : ~ i j 0
    ~ < j / ( vec_len [i] . c ji ) JI {
        : ( Slice i ) x ( slice_window [i] ( slice_from_vec [i] . c ji ) * JI j JI )
        ? & >= ( slice_at [i] x 0 ) 0 | == ( slice_at [i] x 1 ) k == ( slice_at [i] x 2 ) k { ( _unjoin c j ) } {}
        = j + j 1
    }
    ( wake_body c k )
    : ~ i s ( _bi c k B_SHAPE )
    ~ >= s 0 {
        : i after ( _si c s S_NEXT )
        : i t ( vec_at [i] . c tof s )
        ? >= t 0 { ( tree_drop ( vec_at [Tree] . c trees t ) s ) } {}
        ? == t 0 { ( _nset c M_STATIC 1 ) } {}
        ( vec_put [i] . c tof s -1 )
        ( _sset c s S_BODY -2 )
        ( _sset c s S_GEN & + 1 ( _si c s S_GEN ) 0x7FFFFFFF )
        = s after
    }
    ( vec_retain [i] . c fresh \ i x → b { ^ >= ( _si c x S_BODY ) 0 } )
    ? == DYNAMIC ( _bi c k B_MOTION ) { ( _nset c M_BODIES - ( _n c M_BODIES ) 1 ) } {}
    ( _body_set c k B_MOTION -2 )
    ( _body_set c k B_GEN & + 1 ( _bi c k B_GEN ) 0x7FFFFFFF )
    ( _nset c M_REDO 1 )
}

// Where the body's origin is, and how it is turned.
@ body_pose Physics w i body → Placing {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ @ Placing { ( v3_zero ) ( quat_one ) } } {}
    ^ ( _origin c k )
}

@ _origin Core c i k → Placing {
    : Quat q ( _turn c k )
    ^ @ Placing { ( v3_sub ( _mid c k ) ( quat_turned q ( get3 ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN k QN ) Q_MID ) ) ) q }
}

// Its centre of mass.
@ body_middle Physics w i body → V3 {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i k ( body_at c body )
    ^ ? < k 0 ( v3_zero ) ( _mid c k )
}

// How its centre of mass moves, and how it turns.
: Speed { V3 v V3 w }

@ body_speed Physics w i body → Speed {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ @ Speed { ( v3_zero ) ( v3_zero ) } } {}
    : ( Slice f ) v ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN k VN )
    ^ @ Speed { ( get3 v 0 ) ( get3 v 3 ) }
}

@ body_mass Physics w i body → f {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i k ( body_at c body )
    ^ ? < k 0 0.0 ( _q c k Q_MASS )
}

@ body_sleeps Physics w i body → b {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i k ( body_at c body )
    ^ ? < k 0 F != 0 & ASLEEP ( _bi c k B_FLAGS )
}

@ body_tag Physics w i body → i {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i k ( body_at c body )
    ^ ? < k 0 0 ( _bi c k B_TAG )
}

// Puts a body somewhere, at once. (What it was leaning on or pushing wakes up.)
// F, and nothing done, for numbers that cannot be.
@ body_set_pose Physics w i body V3 at Quat turn → b {
    : f qq ( quat_dot turn turn )
    ? & ( v3_within at 1.0e7 ) & > qq 0.5 < qq 2.0 {} { ^ F }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ F } {}
    : Quat q ( quat_unit turn )
    : ( Slice f ) pr ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN k QN )
    : ( Slice f ) ps ( slice_window [f] ( slice_from_vec [f] . c pose ) * PN k PN )
    ( set3 ps 0 ( v3_add at ( quat_turned q ( get3 pr Q_MID ) ) ) )
    ( set4 ps 3 q )
    ( set6 ( slice_from_vec [f] . c spin ) * 6 k ( sym_turned ( get6 pr Q_IINV ) ( rot_of q ) ) )
    ( _reshape c k )
    ( _stir c k )
    ^ T
}

@ body_set_speed Physics w i body V3 v V3 spin → b {
    ? & ( v3_within v 1.0e6 ) ( v3_within spin 1.0e6 ) {} { ^ F }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ F } {}
    ? == STATIC ( _bi c k B_MOTION ) { ^ F } {}
    : ( Slice f ) s ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN k VN )
    ( set3 s 0 v ) ( set3 s 3 spin )
    ( pace_shapes c k )
    ? == KINEMATIC ( _bi c k B_MOTION ) { ( _stir c k ) ( _nset c M_REDO 1 ) } { ( ask_wake c k ) }
    ^ T
}

// A kinematic body on its way to be at `at`, turned so, dt seconds from now.
@ body_move_to Physics w i body V3 at Quat turn f dt → b {
    ? > dt 1.0e-6 {} { ^ F }
    : Placing now ( body_pose w body )
    : V3 mid ( body_middle w body )
    : Quat q ( quat_unit turn )
    : ~ Quat d ( quat_mul q ( quat_conj . now q ) )
    ? < . d w 0.0 { = d @ Quat { - 0.0 . d x - 0.0 . d y - 0.0 . d z - 0.0 . d w } } {}
    : V3 u @ V3 { . d x . d y . d z }
    : f s ( v3_len u )
    : V3 spin ? > s 1.0e-12 ( v3_scale u / * 2.0 ( angle_of s . d w ) * s dt ) ( v3_scale u / 2.0 dt )
    : V3 to ( v3_add at ( quat_turned d ( v3_sub mid . now p ) ) )
    ^ ( body_set_speed w body ( v3_scale ( v3_sub to mid ) / 1.0 dt ) spin )
}

// A force for the next step, N, at a place in the world; more than one add up.
@ body_push Physics w i body V3 force V3 at → b {
    ? & ( v3_within force 1.0e18 ) ( v3_within at 1.0e8 ) {} { ^ F }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ F } {}
    ? == DYNAMIC ( _bi c k B_MOTION ) {} { ^ F }
    : ( Slice f ) o ( slice_window [f] ( slice_from_vec [f] . c force ) * 6 k 6 )
    ( add3 o 0 force )
    ( add3 o 3 ( v3_cross ( v3_sub at ( _mid c k ) ) force ) )
    ( ask_wake c k )
    ^ T
}

// …at its centre of mass, and a torque, N·m.
@ body_force Physics w i body V3 force V3 torque → b {
    ? & ( v3_within force 1.0e18 ) ( v3_within torque 1.0e18 ) {} { ^ F }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ F } {}
    ? == DYNAMIC ( _bi c k B_MOTION ) {} { ^ F }
    : ( Slice f ) o ( slice_window [f] ( slice_from_vec [f] . c force ) * 6 k 6 )
    ( add3 o 0 force ) ( add3 o 3 torque )
    ( ask_wake c k )
    ^ T
}

// A blow, N·s, at a place in the world: its speed changes at once.
@ body_kick Physics w i body V3 blow V3 at → b {
    ? & ( v3_within blow 1.0e18 ) ( v3_within at 1.0e8 ) {} { ^ F }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? < k 0 { ^ F } {}
    ? == DYNAMIC ( _bi c k B_MOTION ) {} { ^ F }
    : ( Slice f ) s ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN k VN )
    : V3 v ( v3_mad ( get3 s 0 ) blow ( _q c k Q_INV ) )
    : V3 o ( v3_add ( get3 s 3 ) ( sym_mul ( get6 ( slice_from_vec [f] . c spin ) * 6 k ) ( v3_cross ( v3_sub at ( _mid c k ) ) blow ) ) )
    ? & ( v3_within v 1.0e6 ) ( v3_within o 1.0e6 ) {} { ^ F }
    ( set3 s 0 v ) ( set3 s 3 o )
    ( pace_shapes c k )
    ( ask_wake c k )
    ^ T
}

@ body_wake Physics w i body → v {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i k ( body_at c body )
    ? >= k 0 { ( ask_wake c k ) } {}
}

// ── joints ──

@ __join Physics w i kind i a i b V3 pa V3 pb Quat frame → !i String {
    ? & ( v3_within pa 1.0e7 ) ( v3_within pb 1.0e7 ) {} { ^ ( __refuse `the place of a joint is not a number, or further than 10 000 km away` ) }
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i ka ( body_at c a )
    : i kb ( body_at c b )
    ? | < ka 0 < kb 0 { ^ ( __refuse `a joint needs two bodies that are there` ) } {}
    ? == ka kb { ^ ( __refuse `a joint is between two different bodies` ) } {}
    ? | == DYNAMIC ( _bi c ka B_MOTION ) == DYNAMIC ( _bi c kb B_MOTION ) {} { ^ ( __refuse `one of the bodies of a joint has to be DYNAMIC` ) }
    : ~ i j / ( vec_len [i] . c ji ) JI
    ?? ( vec_pop [i] . c free_j ) {
        T x → { = j x }
        F → { ( more_i . c ji JI ) ( more_f . c jf JF ) }
    }
    : ( Slice i ) ji ( slice_window [i] ( slice_from_vec [i] . c ji ) * JI j JI )
    : ( Slice f ) jf ( slice_window [f] ( slice_from_vec [f] . c jf ) * JF j JF )
    : ~ i k 0
    ~ < k JF { ( slice_put [f] jf k 0.0 ) = k + k 1 }
    ( slice_put [i] ji 0 kind ) ( slice_put [i] ji 1 ka ) ( slice_put [i] ji 2 kb ) ( slice_put [i] ji 3 0 )
    : Placing oa ( _origin c ka )
    : Placing ob ( _origin c kb )
    ( set3 jf 0 ( quat_turned ( quat_conj . oa q ) ( v3_sub pa . oa p ) ) )
    ( set4 jf 3 ( quat_mul ( quat_conj . oa q ) frame ) )
    ( set3 jf 7 ( quat_turned ( quat_conj . ob q ) ( v3_sub pb . ob p ) ) )
    ( set4 jf 10 ( quat_mul ( quat_conj . ob q ) frame ) )
    ( _body_set c ka B_JOINTS + 1 ( _bi c ka B_JOINTS ) )
    ( _body_set c kb B_JOINTS + 1 ( _bi c kb B_JOINTS ) )
    ( _nset c M_JOINTS + 1 ( _n c M_JOINTS ) )
    ( _nset c M_REDO 1 )
    ( ask_wake c ka ) ( ask_wake c kb )
    : b _new ( set_put . c apart . c n . c tmp M_APART ( apart_key ka kb ) )
    ^ @ !i String { T ( handle_of j ( slice_at [i] ji 4 ) ) }
}

@ __frame_x V3 axis → Quat { : V3 x ( v3_unit axis ) ^ ( quat_of_axes x ( v3_basis_x x ) ( v3_basis_y x ) ) }

@ __way_problem V3 a → b { ^ | ! ( v3_within a 1.0e12 ) < ( v3_dot a a ) 1.0e-18 }

// The two places in the world become one: `at`. The bodies turn freely. Bodies
// that are joined do not touch, unless joint_touch says so.
@ joint_ball Physics w i a i b V3 at → !i String { ^ ( __join w J_BALL a b at at ( quat_one ) ) }

// b stays as it is now, seen from a.
@ joint_fixed Physics w i a i b V3 at → !i String { ^ ( __join w J_FIXED a b at at ( quat_one ) ) }

// b turns about `axis` through `at`.
@ joint_hinge Physics w i a i b V3 at V3 axis → !i String {
    ? ( __way_problem axis ) { ^ ( __refuse `the axis of a joint has no direction` ) } {}
    ^ ( __join w J_HINGE a b at at ( __frame_x axis ) )
}

// b slides along `axis` and does not turn.
@ joint_slider Physics w i a i b V3 at V3 axis → !i String {
    ? ( __way_problem axis ) { ^ ( __refuse `the axis of a joint has no direction` ) } {}
    ^ ( __join w J_SLIDER a b at at ( __frame_x axis ) )
}

// The places pa of a and pb of b stay as far apart as they are now; with
// joint_limits, between those; with joint_spring, on a spring.
@ joint_distance Physics w i a i b V3 pa V3 pb → !i String {
    : !i String r ( __join w J_DISTANCE a b pa pb ( quat_one ) )
    ?? r { T h → { ( __joint_put w h O_REST ( v3_dist pa pb ) ) } F _ → {} }
    ^ r
}

// A shoulder: b's axis stays within `swing` radians of where it is now.
@ joint_cone Physics w i a i b V3 at V3 axis f swing → !i String {
    ? ( __way_problem axis ) { ^ ( __refuse `the axis of a joint has no direction` ) } {}
    ? & >= swing 0.0 <= swing 3.141592653589793 {} { ^ ( __refuse `the swing of a joint is between 0 and π` ) }
    : !i String r ( __join w J_CONE a b at at ( __frame_x axis ) )
    ?? r { T h → { ( __joint_put w h O_CONE swing ) } F _ → {} }
    ^ r
}

// A wheel b on a car a: it turns about `axle`, and its middle `at` moves along
// `up` on a spring that swings `hertz` times a second. joint_motor drives and
// brakes it, joint_steer turns it, joint_limits says how far the spring gives.
@ joint_wheel Physics w i a i b V3 at V3 axle V3 up f hertz f damping → !i String {
    ? | ( __way_problem axle ) ( __way_problem up ) { ^ ( __refuse `the axis of a joint has no direction` ) } {}
    ? & & > hertz 0.0 <= hertz 1000.0 & >= damping 0.0 <= damping 1000.0 {} { ^ ( __refuse `a spring swings more than 0 and at most 1000 times a second, with a damping of 0 to 1000` ) }
    : V3 x ( v3_unit axle )
    : V3 y ( v3_unit_or ( v3_mad up x - 0.0 ( v3_dot up x ) ) ( v3_basis_x x ) )
    : !i String r ( __join w J_WHEEL a b at at ( quat_of_axes x y ( v3_cross x y ) ) )
    ?? r { T h → { ( __joint_put w h O_HERTZ hertz ) ( __joint_put w h O_DAMP damping ) } F _ → {} }
    ^ r
}

@ __joint_put Physics w i joint i what f x → v {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i j ( joint_at c joint )
    ? < j 0 { ^ } {}
    : i at + * JF j what
    ? == x ( vec_at [f] . c jf at ) { ^ } {}
    ( vec_put [f] . c jf at x )
    ( ask_wake c ( vec_at [i] . c ji + * JI j 1 ) )
    ( ask_wake c ( vec_at [i] . c ji + * JI j 2 ) )
}

// How far a hinge turns (-π … π), a slider or a wheel's spring moves, an arm of a
// cone twists, or how long a distance may be: from lo to hi.
@ joint_limits Physics w i joint f lo f hi → b {
    ? & & <= lo hi >= lo -1.0e6 <= hi 1.0e6 {} { ^ F }
    ( __joint_put w joint O_LO lo ) ( __joint_put w joint O_HI hi ) ( __joint_put w joint O_LIMITED 1.0 )
    ^ T
}

// A motor in a hinge, a wheel (radians a second, at most `most` N·m), a slider
// or a distance (m/s, N). `most` 0: none. Speed 0: a brake.
@ joint_motor Physics w i joint f speed f most → b {
    ? & <= ( float_abs speed ) 1.0e6 & >= most 0.0 <= most 1.0e18 {} { ^ F }
    ( __joint_put w joint O_SPEED speed ) ( __joint_put w joint O_MOST most )
    ^ T
}

// A spring in the freedom of a hinge, a slider or a distance, at rest at `rest`.
// `hertz` 0: none.
@ joint_spring Physics w i joint f rest f hertz f damping → b {
    ? & <= ( float_abs rest ) 1.0e6 & & >= hertz 0.0 <= hertz 1000.0 & >= damping 0.0 <= damping 1000.0 {} { ^ F }
    ( __joint_put w joint O_REST rest ) ( __joint_put w joint O_HERTZ hertz ) ( __joint_put w joint O_DAMP damping )
    ^ T
}

// Friction against turning in a ball or a cone joint, N·m.
@ joint_dry Physics w i joint f torque → b {
    ? & >= torque 0.0 <= torque 1.0e18 {} { ^ F }
    ( __joint_put w joint O_DRY torque )
    ^ T
}

// The angle a wheel is steered by.
@ joint_steer Physics w i joint f angle → b {
    ? <= ( float_abs angle ) 100.0 {} { ^ F }
    ( __joint_put w joint O_STEER angle )
    ^ T
}

// Whether the bodies of a joint touch each other.
@ joint_touch Physics w i joint b touch → v {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i j ( joint_at c joint )
    ? < j 0 { ^ } {}
    : i a ( vec_at [i] . c ji + * JI j 1 )
    : i b ( vec_at [i] . c ji + * JI j 2 )
    ? touch { ( set_drop . c apart . c n M_APART ( apart_key a b ) ) } { : b _p ( set_put . c apart . c n . c tmp M_APART ( apart_key a b ) ) }
    ( _reshape c a ) ( _reshape c b )
    ( ask_wake c a ) ( ask_wake c b )
    ( _nset c M_REDO 1 )
}

@ _unjoin Core c i j → v {
    : ( Slice i ) x ( slice_window [i] ( slice_from_vec [i] . c ji ) * JI j JI )
    : i a ( slice_at [i] x 1 )
    : i b ( slice_at [i] x 2 )
    ( slice_put [i] x 0 -1 )
    ( slice_put [i] x 4 & + 1 ( slice_at [i] x 4 ) 0x7FFFFFFF )
    ( vec_push [i] . c free_j j )
    ( _body_set c a B_JOINTS - ( _bi c a B_JOINTS ) 1 )
    ( _body_set c b B_JOINTS - ( _bi c b B_JOINTS ) 1 )
    ( _nset c M_JOINTS - ( _n c M_JOINTS ) 1 )
    ( _nset c M_REDO 1 )
    // they may touch again, unless another joint holds them
    : ~ b more F
    : ~ i k 0
    ~ < k / ( vec_len [i] . c ji ) JI {
        : ( Slice i ) y ( slice_window [i] ( slice_from_vec [i] . c ji ) * JI k JI )
        ? & >= ( slice_at [i] y 0 ) 0 == ( apart_key a b ) ( apart_key ( slice_at [i] y 1 ) ( slice_at [i] y 2 ) ) { = more T } {}
        = k + k 1
    }
    ? more {} { ( set_drop . c apart . c n M_APART ( apart_key a b ) ) }
    ( _reshape c a ) ( _reshape c b )
    ( ask_wake c a ) ( ask_wake c b )
}

@ joint_remove Physics w i joint → v {
    : ( WGuard Core ) g ( rw_write [Core] . w core )
    : Core c ( wguard_get [Core] g )
    : i j ( joint_at c joint )
    ? >= j 0 { ( _unjoin c j ) } {}
}

// How far a hinge has turned, a slider or a wheel's spring moved, a cone swung,
// how long a distance is; for a ball and a fixed joint how far apart its places
// are.
@ joint_state Physics w i joint → f {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i j ( joint_at c joint )
    ? < j 0 { ^ 0.0 } {}
    : i kind ( vec_at [i] . c ji * JI j )
    : Placing oa ( _origin c ( vec_at [i] . c ji + * JI j 1 ) )
    : Placing ob ( _origin c ( vec_at [i] . c ji + * JI j 2 ) )
    : ( Slice f ) o ( slice_window [f] ( slice_from_vec [f] . c jf ) * JF j JF )
    : V3 d ( v3_sub ( v3_add . ob p ( quat_turned . ob q ( get3 o 7 ) ) ) ( v3_add . oa p ( quat_turned . oa q ( get3 o 0 ) ) ) )
    : Rot a ( rot_of ( quat_mul . oa q ( get4 o 3 ) ) )
    : Rot b ( rot_of ( quat_mul . ob q ( get4 o 10 ) ) )
    ? == kind J_HINGE { ^ ( angle_of ( v3_dot . b y . a z ) ( v3_dot . b y . a y ) ) } {}
    ? == kind J_SLIDER { ^ ( v3_dot d . a x ) } {}
    ? == kind J_WHEEL { ^ ( v3_dot d . a y ) } {}
    ? == kind J_CONE { ^ ( angle_of ( v3_len ( v3_cross . a x . b x ) ) ( v3_dot . a x . b x ) ) } {}
    ^ ( v3_len d )
}

// ── what the world is like ──

: PhysicsState { i step i bodies i awake i shapes i joints i pairs i touching i points i parts i batches i colors i between }

@ phys_state Physics w → PhysicsState {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : ~ i awake 0
    : ~ i bodies 0
    : ~ i k 0
    ~ < k ( body_count c ) {
        ? >= ( _bi c k B_MOTION ) 0 { = bodies + bodies 1 } {}
        ? ( _awake c k ) { = awake + awake 1 } {}
        = k + k 1
    }
    : ~ i shapes 0
    = k 0
    ~ < k ( shape_count c ) { ? >= ( _si c k S_BODY ) 0 { = shapes + shapes 1 } {} = k + k 1 }
    : ~ i colors 0
    = k 0
    ~ < k ( _n c M_BATCHES ) { : i x ( vec_at [i] . c bt + * 3 k 2 ) ? > x colors { = colors x } {} = k + k 1 }
    ^ @ PhysicsState { ( _n c M_STEP ) bodies awake shapes ( _n c M_JOINTS ) ( _n c M_PAIRS ) ( _n c M_TOUCH ) ( _n c M_POINTS ) ( _n c M_PARTS ) ( _n c M_BATCHES ) colors ( _n c M_SWAPS ) }
}

// A number made from every bit of every place, turn and speed: the same for two
// worlds that are the same.
@ phys_hash Physics w → i {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : ~ i h 7
    : ~ i k 0
    ~ < k ( body_count c ) {
        ? >= ( _bi c k B_MOTION ) 0 {
            : ~ i j 0
            ~ < j 7 { = h ( mix_bits + * h 31 ( _num_bits ( vec_at [f] . c pose + * PN k j ) ) ) = j + j 1 }
            = j 0
            ~ < j 6 { = h ( mix_bits + * h 31 ( _num_bits ( vec_at [f] . c vel + * VN k j ) ) ) = j + j 1 }
        } {}
        = k + k 1
    }
    ^ h
}

// Kinetic and potential energy (0 at the height of the origin), momentum and
// angular momentum about the origin, of all dynamic bodies.
: PhysicsSums { f kinetic f potential V3 momentum V3 turning f mass }

@ phys_sums Physics w → PhysicsSums {
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : V3 gr ( get3 ( slice_from_vec [f] . c par ) P_GX )
    : ~ f ke 0.0
    : ~ f pe 0.0
    : ~ f mass 0.0
    : ~ V3 p ( v3_zero )
    : ~ V3 l ( v3_zero )
    : ~ i k 0
    ~ < k ( body_count c ) {
        ? == DYNAMIC ( _bi c k B_MOTION ) {
            : ( Slice f ) s ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN k VN )
            : f m ( _q c k Q_MASS )
            : V3 v ( get3 s 0 )
            : V3 o ( get3 s 3 )
            : V3 at ( _mid c k )
            : Rot r ( rot_of ( _turn c k ) )
            : V3 lo ( rot_mul r ( sym_mul ( get6 ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN k QN ) Q_I ) ( rot_tmul r o ) ) )
            = ke + ke * 0.5 + * m ( v3_dot v v ) ( v3_dot o lo )
            = pe - pe * * m ( _q c k Q_GRAV ) ( v3_dot gr at )
            = p ( v3_mad p v m )
            = l ( v3_add l ( v3_add lo ( v3_scale ( v3_cross at v ) m ) ) )
            = mass + mass m
        } {}
        = k + k 1
    }
    ^ @ PhysicsSums { ke pe p l mass }
}

// What happened in the last step. `kind` 1: they touch now, 2: no longer. a and b
// are bodies, sa and sb their shapes; `normal` points from a to b; `speed`: how
// fast they came together.
: Touching { i kind i a i b i sa i sb V3 at V3 normal f speed }

@ __touching Core c i kind i sa i sb V3 at V3 n f speed → Touching {
    : i ba ( _si c sa S_BODY )
    : i bb ( _si c sb S_BODY )
    ^ @ Touching { kind ( handle_of ba ( _bi c ba B_GEN ) ) ( handle_of bb ( _bi c bb B_GEN ) ) ( handle_of sa ( _si c sa S_GEN ) ) ( handle_of sb ( _si c sb S_GEN ) ) at n speed }
}

// Into `out`, which is emptied first.
@ phys_events Physics w ( Vec Touching ) out → v {
    ( vec_clear [Touching] out )
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : i n / ( vec_len [i] . c ev ) 3
    : ( Slice f ) all ( slice_from_vec [f] . c evf )
    : ~ i k 0
    ~ < k n {
        : i sa ( vec_at [i] . c ev + * 3 k 1 )
        : i sb ( vec_at [i] . c ev + * 3 k 2 )
        ? & >= ( _si c sa S_BODY ) 0 >= ( _si c sb S_BODY ) 0 {
            ( vec_push [Touching] out ( __touching c ( vec_at [i] . c ev * 3 k ) sa sb ( get3 all * 7 k ) ( get3 all + 3 * 7 k ) ( slice_at [f] all + 6 * 7 k ) ) )
        } {}
        = k + k 1
    }
}

// Every point where two bodies touch now, of those that are awake; `speed` holds
// how hard it was pushed in the last step, N·s.
@ phys_points Physics w ( Vec Touching ) out → v {
    ( vec_clear [Touching] out )
    : ( RGuard Core ) g ( rw_read [Core] . w core )
    : Core c ( rguard_get [Core] g )
    : Hub h ( arc_get [Hub] . . w crew hub )
    : ~ i k 0
    ~ < k ( _n c M_BATCHES ) {
        : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches k ) )
        : i n / ( vec_len [i] . b ci ) CI
        : ~ i j 0
        ~ < j n {
            : ( Slice i ) ci ( slice_window [i] ( slice_from_vec [i] . b ci ) * CI j CI )
            : ( Slice f32 ) cf ( slice_window [f32] ( slice_from_vec [f32] . b cf ) * CF j CF )
            : i sa ( slice_at [i] ci 0 )
            : i sb ( slice_at [i] ci 1 )
            ? & != 0 & C_TOUCH ( slice_at [i] ci 5 ) & == ( _si c sa S_BODY ) ( slice_at [i] ci 3 ) == ( _si c sb S_BODY ) ( slice_at [i] ci 4 ) {
                : ~ i p 0
                ~ < p ( slice_at [i] ci 6 ) {
                    ( vec_push [Touching] out ( __touching c 1 sa sb ( contact_place c ci cf p ) ( f32at3 cf 32 ) ( f32at cf + 10 p ) ) )
                    = p + p 1
                }
            } {}
            = j + j 1
        }
        ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches k ) b )
        = k + k 1
    }
}
