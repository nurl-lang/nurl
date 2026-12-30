// physics3d/solve.nu — a sub-step: pushes that keep bodies apart, and motion.
//
// Temporal Gauss-Seidel: in each sub-step speeds change by gravity and by the
// pushes of the one before, and every contact corrects them in turn, so that gaps
// close no further than they are wide and bodies inside each other part. Then the
// bodies move, and a second round takes back the speed that was only put in to
// part them. Gaps are measured anew in each sub-step from how the bodies moved.
//
// What rests on something is not pushed about for the last fraction of a
// millimetre (`nigh`, `slop`): corrections that come faster than a pile can carry
// them through make it sway, more and more, until it falls.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `num.nu`
$ `solid.nu`
$ `core.nu`
$ `batch.nu`

// ── bodies ──

// The part's bodies as they are at the start of the step, behind the kinematic
// ones, which every part has.
simd @ room_load Core c inout Room p → v {
    : i nk ( vec_len [i] . c kin )
    : i n + + 1 nk ( vec_len [i] . p ids )
    ( vec_clear [f] . p bs ) ( vec_clear [f] . p bc ) ( vec_clear [i] . p spun )
    ( more_f . p bs * BS n )
    ( more_f . p bc * BC n )
    : ( Slice f ) bs ( slice_from_vec [f] . p bs )
    : ( Slice f ) bc ( slice_from_vec [f] . p bc )
    : ~ i k 0
    ~ < k n {
        : ( Slice f ) s ( slice_window [f] bs * BS k BS )
        : ( Slice f ) q ( slice_window [f] bc * BC k BC )
        ( slice_put [f] s X_DR 1.0 ) ( slice_put [f] s + X_DR 4 1.0 ) ( slice_put [f] s + X_DR 8 1.0 )
        ( slice_put [f] q 3 1.0 ) ( slice_put [f] q 7 1.0 )
        ( slice_put [f] q 35 2.99 )
        ? > k 0 {
            : b mine > k nk
            : i id ? mine ( vec_at [i] . p ids - - k 1 nk ) ( vec_at [i] . c kin - k 1 )
            : ( Slice f ) v ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN id VN )
            : Quat r ( _turn c id )
            ( set4 q 0 r ) ( set4 q 4 r )
            ( set3 q 28 ( _mid c id ) )
            ? & mine ! ( _awake c id ) {} {
                ( set3 s 0 ( get3 v 0 ) ) ( set3 s X_W ( get3 v 3 ) )
                ( slice_put [f] s X_KIND 1.0 )
            }
            ? & mine ( _awake c id ) {
                : ( Slice f ) pr ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN id QN )
                : ( Slice f ) fo ( slice_window [f] ( slice_from_vec [f] . c force ) * 6 id 6 )
                : f im ( slice_at [f] pr Q_INV )
                : Sym3 iw ( get6 ( slice_from_vec [f] . c spin ) * 6 id )
                ( slice_put [f] s X_KIND 2.0 )
                ( slice_put [f] s X_INV im )
                ( set6 s X_IW iw )
                : Sym3 own ( get6 pr Q_I )
                ( set6 q 8 own ) ( set6 q 14 ( get6 pr Q_IINV ) )
                : V3 g @ V3 { ( _par c P_GX ) ( _par c + P_GX 1 ) ( _par c + P_GX 2 ) }
                ( set3 q 20 ( v3_mad ( v3_scale g ( slice_at [f] pr Q_GRAV ) ) ( get3 fo 0 ) im ) )
                ( set3 q 23 ( sym_mul iw ( get3 fo 3 ) ) )
                ( slice_put [f] q 26 ( slice_at [f] pr Q_DRAG ) )
                ( slice_put [f] q 27 ( slice_at [f] pr Q_SPIN ) )
                : f most ( f_max . own xx ( f_max . own yy . own zz ) )
                : f off + + ( float_abs . own xy ) ( float_abs . own xz ) ( float_abs . own yz )
                : f unlike + + ( float_abs - . own xx . own yy ) ( float_abs - . own yy . own zz ) off
                ( slice_put [f] q 31 ? < unlike * 1.0e-9 most 1.0 0.0 )
                ( slice_put [f] q 35 ( slice_at [f] pr Q_FAR ) )
            } {}
        } {}
        = k + k 1
    }
}

// A speed no faster than `most`; none for one that is no number.
inline @ __at_most V3 v f most → V3 {
    : f vv ( v3_dot v v )
    ? <= vv * most most { ^ v } {}
    : f m ( f_max ( float_abs . v x ) ( f_max ( float_abs . v y ) ( float_abs . v z ) ) )
    ? < m 1.0e300 {} { ^ ( v3_zero ) }
    : V3 u ( v3_scale v / 1.0 m )
    ^ ( v3_scale u / most ( v3_len u ) )
}

// Speeds change: by what the contacts pushed with last, by gravity and forces.
simd @ room_push inout Room p f h f fastest → v {
    : ( Slice f ) bs ( slice_from_vec [f] . p bs )
    : ( Slice f ) bc ( slice_from_vec [f] . p bc )
    : i n / ( slice_len [f] bs ) BS
    : ~ i k 0
    ~ < k n {
        : ( Slice f ) s ( slice_window [f] bs * BS k BS )
        ? >= ( slice_at [f] s X_KIND ) 2.0 {
            : ( Slice f ) q ( slice_window [f] bc * BC k BC )
            : f kv / 1.0 + 1.0 * h ( slice_at [f] q 26 )
            : f kw / 1.0 + 1.0 * h ( slice_at [f] q 27 )
            ( set3 s 0 ( __at_most ( v3_add ( v3_scale ( v3_mad ( get3 s 0 ) ( get3 q 20 ) h ) kv ) ( get3 s X_AV ) ) fastest ) )
            ( set3 s X_W ( __at_most ( v3_add ( v3_scale ( v3_mad ( get3 s X_W ) ( get3 q 23 ) h ) kw ) ( get3 s X_AW ) ) / 2.0 h ) )
            // (what something pushes at is not falling)
            : b held > ( v3_dot ( get3 s X_AV ) ( get3 s X_AV ) ) 0.0
            ( set3 q 32 ? held ( v3_all 1.0e200 ) ( get3 s 0 ) )
            ( set3 s X_AV ( v3_zero ) ) ( set3 s X_AW ( v3_zero ) )
        } {}
        = k + k 1
    }
}

// The bodies move as fast as they are now.
simd @ room_move inout Room p f h f fastest → v {
    : ( Slice f ) bs ( slice_from_vec [f] . p bs )
    : ( Slice f ) bc ( slice_from_vec [f] . p bc )
    : i n / ( slice_len [f] bs ) BS
    ( vec_clear [i] . p spun )
    // a third of a turn at most in one sub-step
    : f wmost / 2.0 h
    : ~ i k 1
    ~ < k n {
        : ( Slice f ) s ( slice_window [f] bs * BS k BS )
        : f kind ( slice_at [f] s X_KIND )
        ? > kind 0.0 {
            : ( Slice f ) q ( slice_window [f] bc * BC k BC )
            : V3 v ( __at_most ( get3 s 0 ) fastest )
            : V3 w ( __at_most ( get3 s X_W ) wmost )
            ( set3 s 0 v ) ( set3 s X_W w )
            : f ww ( v3_dot w w )
            // (where nothing touches it, a body falls along the parabola itself)
            : V3 acc ( get3 q 20 )
            : b falls & & >= kind 2.0 == 0.0 ( v3_dist v ( get3 q 32 ) ) < * h ( v3_len acc ) fastest
            : f half ? falls * -0.5 h 0.0
            ( set3 s X_DP ( v3_mad ( v3_mad ( get3 s X_DP ) v h ) ( get3 q 20 ) * half h ) )
            ? > ww 0.0 {
                : Quat q0 ( get4 q 0 )
                : ~ Quat q1 q0
                ? & & >= kind 2.0 == ( slice_at [f] q 31 ) 0.0 > ww 0.01 {
                    // a body that is not the same all round tumbles: what stays is
                    // its angular momentum, not its spin
                    : Sym3 own ( get6 q 8 )
                    : Sym3 inv ( get6 q 14 )
                    : Rot r ( rot_of q0 )
                    : ~ V3 l ( rot_mul r ( sym_mul own ( rot_tmul r w ) ) )
                    // (a tenth of a radian at a time)
                    : i parts + 1 # i * 10.0 * h ( float_sqrt ww )
                    : f part / h # f parts
                    : ~ V3 now w
                    : ~ i j 0
                    ~ < j parts {
                        : ~ V3 mid ( __spin_at q1 l inv now * 0.5 part )
                        = mid ( __spin_at q1 l inv mid * 0.5 part )
                        = mid ( __spin_at q1 l inv mid * 0.5 part )
                        : Quat next ( quat_spun q1 ( v3_scale mid part ) )
                        : Rot e ( rot_of next )
                        : V3 then ( rot_mul e ( sym_mul inv ( rot_tmul e l ) ) )
                        // (of a needle the least error in its turn makes a great spin
                        // about its axis: there the spin stays, and with it the energy)
                        : f had ( v3_dot now l )
                        ? < ( float_abs - ( v3_dot then l ) had ) * 1.0e-3 had { = q1 next = now then } {
                            = q1 ( quat_spun q1 ( v3_scale now part ) )
                            : Rot k ( rot_of q1 )
                            = l ( rot_mul k ( sym_mul own ( rot_tmul k now ) ) )
                        }
                        = j + j 1
                    }
                    ( set3 s X_W now )
                } { = q1 ( quat_spun q0 ( v3_scale w h ) ) }
                ( set4 q 0 q1 )
                : Rot d ( rot_of ( quat_mul q1 ( quat_conj ( get4 q 4 ) ) ) )
                ? | ( __spun kind ) < + + . . d x x . . d y y . . d z z ( slice_at [f] q 35 ) {
                    ( vec_push [i] . p spun k )
                    ( slice_put [f] s X_KIND + 0.5 ? >= kind 2.0 2.0 1.0 )
                    ? & >= kind 2.0 == ( slice_at [f] q 31 ) 0.0 { ( set6 s X_IW ( sym_turned ( get6 q 14 ) ( rot_of q1 ) ) ) } {}
                } {}
                ( set3 s X_DR . d x ) ( set3 s + X_DR 3 . d y ) ( set3 s + X_DR 6 . d z )
            } {}
        } {}
        = k + k 1
    }
}

// The spin of a body with angular momentum l after turning by w for a time h.
@ __spin_at Quat q V3 l Sym3 inv V3 w f h → V3 {
    : Rot r ( rot_of ( quat_spun q ( v3_scale w h ) ) )
    ^ ( rot_mul r ( sym_mul inv ( rot_tmul r l ) ) )
}

// What came of the step: for each body of the part — and for the kinematic ones
// in the first part — its pose, its speeds, how long it has been still, its
// inverse inertia; and which shapes have left their boxes.
: i RS 20

simd @ room_save Core c inout Room p i k f dt → v {
    ( vec_clear [i] . p wide ) ( vec_clear [f] . p wbox ) ( vec_clear [i] . p fast )
    ( vec_clear [i] . p sid ) ( vec_clear [f] . p shapes )
    : i nk ( vec_len [i] . c kin )
    : i n + + 1 nk ( vec_len [i] . p ids )
    ( vec_clear [f] . p out )
    ( more_f . p out * RS n )
    : ( Slice f ) out ( slice_from_vec [f] . p out )
    : ( Slice f ) bs ( slice_from_vec [f] . p bs )
    : ( Slice f ) bc ( slice_from_vec [f] . p bc )
    : ( Slice f ) sb ( slice_from_vec [f] . c sb )
    : ~ i j ? == k 0 1 + 1 nk
    ~ < j n {
        : ( Slice f ) s ( slice_window [f] bs * BS j BS )
        : ( Slice f ) q ( slice_window [f] bc * BC j BC )
        : ( Slice f ) o ( slice_window [f] out * RS j RS )
        : f kind ( slice_at [f] s X_KIND )
        ? > kind 0.0 {
            : i id ? > j nk ( vec_at [i] . p ids - - j 1 nk ) ( vec_at [i] . c kin - j 1 )
            // A body that is no longer anywhere, or further away than numbers are fine
            // enough for, stays where it was and stands still.
            : b lost ! & & ( v3_within ( v3_add ( get3 q 28 ) ( get3 s X_DP ) ) 1.0e9 ) & ( v3_within ( get3 s 0 ) 1.0e9 ) ( v3_within ( get3 s X_W ) 1.0e9 ) ( near_one ( get4 q 0 ) )
            : V3 v ? lost ( v3_zero ) ( get3 s 0 )
            : V3 w ? lost ( v3_zero ) ( get3 s X_W )
            : V3 dp ? lost ( v3_zero ) ( get3 s X_DP )
            : V3 at ( v3_add ( get3 q 28 ) dp )
            : Quat r ? lost ( get4 q 4 ) ( get4 q 0 )
            ( set3 o 0 at ) ( set4 o 3 r )
            ( set3 o 7 v ) ( set3 o 10 w )
            : f full ( _q c id Q_OUTER )
            : f outer ( f_min 1.0e3 full )
            : f fv ( v3_len v )
            : f fw ( v3_len w )
            : f inner ( _q c id Q_INNER )
            ? >= kind 2.0 {
                ( set6 o 14 ( sym_turned ( get6 q 14 ) ( rot_of r ) ) )
                : f speed + fv * outer fw
                : f was ( vec_at [f] . c vel + * VN id 6 )
                ( slice_put [f] o 13 ? & < speed ( _par c P_SLEEPV ) == 0 & RESTLESS ( _bi c id B_FLAGS ) + was dt 0.0 )
                : f far ( v3_len dp )
                // (a tip that turns comes no further out than it reaches)
                ? | | > far * 0.5 inner > ( f_min ( _q c id Q_SWING ) * dt * outer fw ) * 0.5 inner & != 0 & BULLET ( _bi c id B_FLAGS ) > + far * dt * outer fw * 0.25 inner { ( vec_push [i] . p fast id ) } {}
            } {}
            // how far any point of it went: the chord of its turn, twice, is more than
            // half its arc
            : Quat r0 ( get4 q 4 )
            : Quat dr @ Quat { - . r x . r0 x - . r y . r0 y - . r z . r0 z - . r w . r0 w }
            : f trip + ( v3_len dp ) * * 4.0 full ( float_sqrt ( quat_dot dr dr ) )
            : f pace + fv * full fw
            : ~ i sh ( _bi c id B_SHAPE )
            ~ >= sh 0 {
                : Placing sp ( shape_pose c sh at r )
                : Box3 b ( shape_box3_at c sh sp )
                : i so ( vec_len [f] . p shapes )
                ( vec_push [i] . p sid sh )
                ( more_f . p shapes SWN )
                : ( Slice f ) sw ( slice_window [f] ( slice_from_vec [f] . p shapes ) so SWN )
                ( set3 sw 0 . sp p ) ( set4 sw 3 . sp q ) ( setbox sw 7 b )
                ( slice_put [f] sw W_TRIP + trip ( vec_at [f] . c sw + * SWN sh W_TRIP ) )
                ( slice_put [f] sw W_PACE pace ) ( slice_put [f] sw W_SPIN * full fw )
                // (where it is, and where the next step takes it)
                : V3 on ( v3_scale v dt )
                : Box3 next ( box3_join b @ Box3 { ( v3_add . b lo on ) ( v3_add . b hi on ) } )
                ? ( box3_holds ( getbox sb * 6 sh ) next ) {} {
                    : Box3 e ( wide_box b on ( _sn c sh N_INNER ) )
                    ( vec_push [i] . p wide sh )
                    ( vec_push [f] . p wbox . . e lo x ) ( vec_push [f] . p wbox . . e lo y ) ( vec_push [f] . p wbox . . e lo z )
                    ( vec_push [f] . p wbox . . e hi x ) ( vec_push [f] . p wbox . . e hi y ) ( vec_push [f] . p wbox . . e hi z )
                }
                = sh ( _si c sh S_NEXT )
            }
        } {}
        = j + j 1
    }
}

// ── contacts ──

// One number for each of four points. (Written out, so that the compiler does
// them side by side.)
: F4 { f a f b f c f d }

inline @ __f4 ( Slice f32 ) kf i k → F4 { ^ @ F4 { ( f32at kf k ) ( f32at kf + k 1 ) ( f32at kf + k 2 ) ( f32at kf + k 3 ) } }

inline @ __f4_put ( Slice f32 ) kf i k F4 x → v { ( f32put kf k . x a ) ( f32put kf + k 1 . x b ) ( f32put kf + k 2 . x c ) ( f32put kf + k 3 . x d ) }

inline @ __f4_sub F4 x F4 y → F4 { ^ @ F4 { - . x a . y a - . x b . y b - . x c . y c - . x d . y d } }

inline @ __f4_max F4 x F4 y → F4 { ^ @ F4 { ( f_max . x a . y a ) ( f_max . x b . y b ) ( f_max . x c . y c ) ( f_max . x d . y d ) } }

inline @ __f4_sum F4 x → f { ^ + + + . x a . x b . x c . x d }

inline @ __f4_dot F4 x F4 y → f { ^ + + + * . x a . y a * . x b . y b * . x c . y c * . x d . y d }

// Four places with their x, y and z from k on: each times v, and f added.
inline @ __f4_along ( Slice f32 ) kf i k V3 v f f → F4 {
    : F4 x ( __f4 kf k )
    : F4 y ( __f4 kf + k 4 )
    : F4 z ( __f4 kf + k 8 )
    ^ @ F4 {
        + + + * . x a . v x * . y a . v y * . z a . v z f
        + + + * . x b . v x * . y b . v y * . z b . v z f
        + + + * . x c . v x * . y c . v y * . z c . v z f
        + + + * . x d . v x * . y d . v y * . z d . v z f
    }
}

// Their sum, each times how much there is of it.
inline @ __f4_of ( Slice f32 ) kf i k F4 w → V3 { ^ @ V3 { ( __f4_dot ( __f4 kf k ) w ) ( __f4_dot ( __f4 kf + k 4 ) w ) ( __f4_dot ( __f4 kf + k 8 ) w ) } }

inline @ _pull ( Slice f ) s V3 p V3 m f sign → v {
    : f k * sign ( slice_at [f] s X_INV )
    ( add3 s 0 ( v3_scale p k ) )
    ( add3 s X_W ( v3_scale ( sym_mul ( get6 s X_IW ) m ) sign ) )
}

inline @ _pull_later ( Slice f ) s V3 p V3 m f sign → v {
    : f k * sign ( slice_at [f] s X_INV )
    ( add3 s X_AV ( v3_scale p k ) )
    ( add3 s X_AW ( v3_scale ( sym_mul ( get6 s X_IW ) m ) sign ) )
}

// How often the points of one contact are gone over, and how much further than
// asked the second round goes.
: i ROUNDS 3

: f OVER 0.4

// How a step pushes: 1 / sub-step, the fastest it pushes bodies out of each
// other, whether softly, whether to push again with as much in the next one.
: Push { f h f per f out b soft b again }

// One point of a contact in one round: how hard it pushes now. `was`: before this
// round, d: how much of that came in this sub-step, v: how much faster the point
// is without any of it than it should be, `diag`: one over how a push changes it.
inline @ __press f was f d f v f diag → f {
    ^ ( f_max 0.0 - - was d * diag v )
}

// A push that goes on from l to n, and some of the way again: but never by more
// than a tenth of what it was, so that a blow is not answered with a bounce.
inline @ __further f n f l f over → f { ^ ( f_max 0.0 + n ( f_clamp * over - n l * -0.1 l * 0.1 l ) ) }

// The speed a gap s (below 0: how deep it is) asks for.
inline @ __bias f s Push u f rate f nigh f slop → f {
    ^ ? > s nigh * - s nigh . u per ? & . u soft < s - 0.0 slop ( f_max * rate + s slop - 0.0 . u out ) 0.0
}

// How fast two bodies come together at a point: v when nobody pushes, a gap s
// away. Where they meet within the sub-step, without the speed that gravity
// (`pull` in a whole one) would have added after that.
inline @ __came ( Slice f32 ) kf i at f v f s f h f pull → v {
    : f way * v h
    : f late ? >= + s way 0.0 0.0 ? > s 0.0 / + s way way 1.0
    : f x - v * late pull
    ? < x ( f32at kf at ) { ( f32put kf at x ) } {}
}

simd @ contacts_solve Batch b ( Slice f ) as ( Slice f ) bs Push u b back → v {
    : ( Slice i ) ki_all ( slice_from_vec [i] . b ki )
    : ( Slice f32 ) kf_all ( slice_from_vec [f32] . b kf )
    : i n / ( slice_len [i] ki_all ) KI
    // there and back: what presses on a stack goes through all of it in one round
    : i way ? back -1 1
    : ~ i j ? back - n 1 0
    ~ & >= j 0 < j n {
        : ( Slice i ) ki ( slice_window [i] ki_all * KI j KI )
        : ( Slice f32 ) kf ( slice_window [f32] kf_all * KF j KF )
        : ( Slice f ) a ( slice_window [f] as * BS ( slice_at [i] ki 0 ) BS )
        : ( Slice f ) c ( slice_window [f] bs * BS ( slice_at [i] ki 1 ) BS )
        : i m ( slice_at [i] ki 2 )
        : V3 nn ( f32at3 kf 0 )
        : V3 t1 ( f32at3 kf 3 )
        : V3 t2 ( v3_cross nn t1 )
        : V3 dc ( f32at3 kf 6 )
        : V3 rf ( f32at3 kf 9 )
        // along the surface, as far as the points were pressed together
        : F4 l ( __f4 kf F_PUSH )
        : f all ( __f4_sum l )
        ? > all 0.0 {
            : V3 wa ( get3 a X_W )
            : V3 wb ( get3 c X_W )
            : V3 dw ( v3_sub wb wa )
            : V3 v ( v3_add ( v3_sub ( v3_add ( get3 c 0 ) ( v3_cross wb dc ) ) ( get3 a 0 ) ) ( v3_cross dw rf ) )
            : f v1 ( v3_dot v t1 )
            : f v2 ( v3_dot v t2 )
            : f k0 ( f32at kf F_K )
            : f k1 ( f32at kf + F_K 1 )
            : f k2 ( f32at kf + F_K 2 )
            : f f1 ( f32at kf F_T1 )
            : f f2 ( f32at kf F_T2 )
            : ~ f g1 - f1 + * k0 v1 * k1 v2
            : ~ f g2 - f2 + * k1 v1 * k2 v2
            : f most * ( f32at kf F_MU ) all
            : f gg + * g1 g1 * g2 g2
            ? > gg * most most { : f s / most ( float_sqrt gg ) = g1 * g1 s = g2 * g2 s } {}
            ( f32put kf F_T1 g1 ) ( f32put kf F_T2 g2 )
            : V3 p ( v3_mad ( v3_scale t1 - g1 f1 ) t2 - g2 f2 )
            : ~ V3 mo ( v3_cross rf p )
            // against turning on the spot
            : f tm * ( f32at kf F_MU ) ( __f4_dot l ( __f4 kf F_ARM ) )
            : f tw ( f32at kf F_TW )
            : f nt ( f_clamp - tw * ( f32at kf F_TWIST ) ( v3_dot dw nn ) - 0.0 tm tm )
            ( f32put kf F_TW nt )
            = mo ( v3_mad mo nn - nt tw )
            // against rolling
            : f roll ( f32at kf F_ROLL )
            ? > roll 0.0 {
                : Sym3 kr @ Sym3 { ( f32at kf F_KROLL ) ( f32at kf + F_KROLL 1 ) ( f32at kf + F_KROLL 2 ) ( f32at kf + F_KROLL 3 ) ( f32at kf + F_KROLL 4 ) ( f32at kf + F_KROLL 5 ) }
                : V3 was ( f32at3 kf F_RO )
                : ~ V3 now ( v3_sub was ( sym_mul kr dw ) )
                : f ll ( v3_len now )
                : f rm * roll all
                ? > ll rm { = now ( v3_scale now / rm ll ) } {}
                ( f32put3 kf F_RO now )
                = mo ( v3_add mo ( v3_sub now was ) )
            } {}
            ( _pull a p mo -1.0 )
            ( _pull c p ( v3_add mo ( v3_cross dc p ) ) 1.0 )
        } {}
        // apart
        : V3 wa ( get3 a X_W )
        : V3 wb ( get3 c X_W )
        : V3 dw ( v3_sub wb wa )
        : f un ( v3_dot nn ( v3_sub ( v3_add ( get3 c 0 ) ( v3_cross wb dc ) ) ( get3 a 0 ) ) )
        : V3 na @ V3 { ( v3_dot ( get3 a X_DR ) nn ) ( v3_dot ( get3 a + X_DR 3 ) nn ) ( v3_dot ( get3 a + X_DR 6 ) nn ) }
        : V3 nb @ V3 { ( v3_dot ( get3 c X_DR ) nn ) ( v3_dot ( get3 c + X_DR 3 ) nn ) ( v3_dot ( get3 c + X_DR 6 ) nn ) }
        : V3 dn ( v3_sub nb na )
        : f flat + ( v3_dot nn ( v3_sub ( get3 c X_DP ) ( get3 a X_DP ) ) ) ( v3_dot dc ( v3_sub nb nn ) )
        : f base + flat + * ( f32at kf F_ROUND ) - ( v3_dot nn na ) 1.0 * ( f32at kf + F_ROUND 1 ) - ( v3_dot nn nb ) 1.0
        : f rate ( f32at kf F_RATE )
        : f nigh ( f32at kf F_NIGH )
        : f slop ( f32at kf F_SLOP )
        : b hops > ( f32at kf F_BOUNCE ) 0.0
        // Four points at once, in rounds: a push at one of them changes the speed
        // at the others by the numbers from F_A on, and the bodies are asked only
        // before and after. A point that is not there has a mass of nothing.
        : F4 s ( __f4_along kf F_R dn base )
        : F4 gap ( __f4 kf F_GAP )
        : f s0 + . s a . gap a
        : f s1 + . s b . gap b
        : f s2 + . s c . gap c
        : f s3 + . s d . gap d
        : F4 v ( __f4_along kf F_X dw un )
        ? & . u soft | hops == all 0.0 {
            : f pull * . u h ( f32at kf F_PULL )
            ( __came kf F_CAME . v a s0 . u h pull )
            ? > m 1 { ( __came kf + F_CAME 1 . v b s1 . u h pull ) } {}
            ? > m 2 { ( __came kf + F_CAME 2 . v c s2 . u h pull ) } {}
            ? > m 3 { ( __came kf + F_CAME 3 . v d s3 . u h pull ) } {}
        } {}
        // the speeds they are to have
        : f b0 + . v a ( __bias s0 u rate nigh slop )
        : f b1 + . v b ( __bias s1 u rate nigh slop )
        : f b2 + . v c ( __bias s2 u rate nigh slop )
        : f b3 + . v d ( __bias s3 u rate nigh slop )
        // apart and not pushed: nothing to do
        ? & == all 0.0 & & >= b0 0.0 >= b1 0.0 & >= b2 0.0 >= b3 0.0 {
            = j + j way
            continue
        } {}
        : f a00 ( f32at kf F_A )
        : f a01 ( f32at kf + F_A 1 )
        : f a02 ( f32at kf + F_A 2 )
        : f a03 ( f32at kf + F_A 3 )
        : f a11 ( f32at kf + F_A 4 )
        : f a12 ( f32at kf + F_A 5 )
        : f a13 ( f32at kf + F_A 6 )
        : f a22 ( f32at kf + F_A 7 )
        : f a23 ( f32at kf + F_A 8 )
        : f a33 ( f32at kf + F_A 9 )
        : ~ f n0 . l a
        : ~ f n1 . l b
        : ~ f n2 . l c
        : ~ f n3 . l d
        : f over ? . u soft 0.0 OVER
        : ~ i turn ? == m 1 0 ROUNDS
        ~ >= turn 0 {
            = n0 ( __press n0 - n0 . l a + + + * a01 - n1 . l b * a02 - n2 . l c * a03 - n3 . l d b0 a00 )
            = n1 ( __press n1 - n1 . l b + + + * a01 - n0 . l a * a12 - n2 . l c * a13 - n3 . l d b1 a11 )
            = n2 ( __press n2 - n2 . l c + + + * a02 - n0 . l a * a12 - n1 . l b * a23 - n3 . l d b2 a22 )
            = n3 ( __press n3 - n3 . l d + + + * a03 - n0 . l a * a13 - n1 . l b * a23 - n2 . l c b3 a33 )
            = turn - turn 1
        }
        // a little further than asked: what lies in long rows settles sooner so
        = n0 ( __further n0 . l a over )
        = n1 ( __further n1 . l b over )
        = n2 ( __further n2 . l c over )
        = n3 ( __further n3 . l d over )
        : F4 now @ F4 { n0 n1 n2 n3 }
        ( __f4_put kf F_PUSH now )
        ( __f4_put kf F_TOP ( __f4_max now ( __f4 kf F_TOP ) ) )
        : F4 d ( __f4_sub now l )
        : V3 p ( v3_scale nn ( __f4_sum d ) )
        : V3 mo ( __f4_of kf F_X d )
        ( _pull a p mo -1.0 )
        ( _pull c p ( v3_add mo ( v3_cross dc p ) ) 1.0 )
        ? . u again { ( _press_again kf a c nn t1 t2 dc rf ) } {}
        = j + j way
    }
}

inline @ __spun f kind → b { ^ | == kind 1.5 == kind 2.5 }

// Contacts of bodies that have turned far since the step began hold them where they
// are now. What touches goes with the body that turned more; where a shape is
// round, its middle turns with it and the place under that touches.
simd @ contacts_turned Batch b ( Slice f ) as ( Slice f ) bs → v {
    ? == ( vec_len [f32] . b kb ) 0 { ( vec_extend [f32] . b kb . b kf ) } {}
    : ( Slice f ) at ( slice_from_vec [f] . b arms )
    : i n / ( vec_len [i] . b ki ) KI
    : ~ i j 0
    ~ < j n {
        : ( Slice i ) ki ( slice_window [i] ( slice_from_vec [i] . b ki ) * KI j KI )
        : ( Slice f32 ) kf ( slice_window [f32] ( slice_from_vec [f32] . b kf ) * KF j KF )
        : ( Slice f32 ) k0 ( slice_window [f32] ( slice_from_vec [f32] . b kb ) * KF j KF )
        = j + j 1
        : ( Slice f ) a ( slice_window [f] as * BS ( slice_at [i] ki 0 ) BS )
        : ( Slice f ) c ( slice_window [f] bs * BS ( slice_at [i] ki 1 ) BS )
        : Rot da @ Rot { ( get3 a X_DR ) ( get3 a + X_DR 3 ) ( get3 a + X_DR 6 ) }
        : Rot db @ Rot { ( get3 c X_DR ) ( get3 c + X_DR 3 ) ( get3 c + X_DR 6 ) }
        ? | ( __spun ( slice_at [f] a X_KIND ) ) ( __spun ( slice_at [f] c X_KIND ) ) {} { continue }
        : b on_b < + + . . db x x . . db y y . . db z z + + . . da x x . . da y y . . da z z
        : i m ( slice_at [i] ki 2 )
        : V3 n ( f32at3 k0 0 )
        : V3 dc0 ( f32at3 k0 6 )
        : V3 apart ( v3_sub ( get3 c X_DP ) ( get3 a X_DP ) )
        : V3 dc ( v3_sub dc0 apart )
        : V3 ea ( v3_scale n ( f32at k0 F_ROUND ) )
        : V3 eb ( v3_scale n ( f32at k0 + F_ROUND 1 ) )
        : V3 na ( rot_tmul da n )
        : V3 nb ( rot_tmul db n )
        : V3 dn ( v3_sub nb na )
        // what the gaps are measured from in every round
        : f base + + ( v3_dot n apart ) ( v3_dot dc ( v3_sub nb n ) ) + * ( f32at k0 F_ROUND ) - ( v3_dot n na ) 1.0 * ( f32at k0 + F_ROUND 1 ) - ( v3_dot n nb ) 1.0
        : ~ V3 rf ( v3_zero )
        : ~ i k 0
        ~ < k m {
            : V3 r0 @ V3 { ( f32at k0 + F_R k ) ( f32at k0 + + F_R 4 k ) ( f32at k0 + + F_R 8 k ) }
            : V3 pa ( v3_add ( rot_mul da ( v3_sub r0 ea ) ) ea )
            : V3 pb ( v3_sub ( v3_sub ( rot_mul db ( v3_add ( v3_add r0 dc0 ) eb ) ) eb ) dc )
            : V3 r ? on_b pb pa
            ( f32put kf + F_GAP k - + ( f32at k0 + F_GAP k ) ( v3_dot n ( v3_sub pb pa ) ) + base ( v3_dot r dn ) )
            ( set3 at + 24 * 3 k r )
            = rf ( v3_add rf r )
            = k + k 1
        }
        : Sym3 ia ( get6 a X_IW )
        : Sym3 ib ( get6 c X_IW )
        : V3 t1 ( f32at3 k0 3 )
        ( contact_arms kf m n t1 ( v3_cross n t1 ) dc ( v3_scale rf / 1.0 # f m ) + ( slice_at [f] a X_INV ) ( slice_at [f] c X_INV ) ia ib at )
        ? > ( f32at kf F_ROLL ) 0.0 { ( contact_rolls kf ia ib ) } {}
    }
}

// The next sub-step starts with what this one ended with.
inline @ _press_again ( Slice f32 ) kf ( Slice f ) a ( Slice f ) c V3 nn V3 t1 V3 t2 V3 dc V3 rf → v {
    : F4 l ( __f4 kf F_PUSH )
    : f sum ( __f4_sum l )
    : ~ V3 mo ( __f4_of kf F_X l )
    ? > sum 0.0 {
        : V3 fr ( v3_mad ( v3_scale t1 ( f32at kf F_T1 ) ) t2 ( f32at kf F_T2 ) )
        : V3 p ( v3_mad fr nn sum )
        = mo ( v3_add ( v3_mad mo nn ( f32at kf F_TW ) ) ( v3_add ( v3_cross rf fr ) ( f32at3 kf F_RO ) ) )
        ( _pull_later a p mo -1.0 )
        ( _pull_later c p ( v3_add mo ( v3_cross dc p ) ) 1.0 )
    } {
        // nothing presses any more: no friction either
        ( f32put kf F_T1 0.0 ) ( f32put kf F_T2 0.0 ) ( f32put kf F_TW 0.0 ) ( f32put3 kf F_RO ( v3_zero ) )
    }
}

// What the last step pushed with, for the first sub-step.
simd @ contacts_warm Batch b ( Slice f ) as ( Slice f ) bs → v {
    : i n / ( vec_len [i] . b ki ) KI
    : ~ i j 0
    ~ < j n {
        : ( Slice i ) ki ( slice_window [i] ( slice_from_vec [i] . b ki ) * KI j KI )
        : ( Slice f32 ) kf ( slice_window [f32] ( slice_from_vec [f32] . b kf ) * KF j KF )
        : V3 nn ( f32at3 kf 0 )
        : V3 t1 ( f32at3 kf 3 )
        ( _press_again kf ( slice_window [f] as * BS ( slice_at [i] ki 0 ) BS ) ( slice_window [f] bs * BS ( slice_at [i] ki 1 ) BS ) nn t1 ( v3_cross nn t1 ) ( f32at3 kf 6 ) ( f32at3 kf 9 ) )
        = j + j 1
    }
}

// Bodies that came together faster than `least` part again.
simd @ contacts_bounce Batch b ( Slice f ) as ( Slice f ) bs f least → v {
    : i n / ( vec_len [i] . b ki ) KI
    : ~ i j 0
    ~ < j n {
        : ( Slice f32 ) kf ( slice_window [f32] ( slice_from_vec [f32] . b kf ) * KF j KF )
        : f e ( f32at kf F_BOUNCE )
        ? > e 0.0 {
            : ( Slice i ) ki ( slice_window [i] ( slice_from_vec [i] . b ki ) * KI j KI )
            : ( Slice f ) a ( slice_window [f] as * BS ( slice_at [i] ki 0 ) BS )
            : ( Slice f ) c ( slice_window [f] bs * BS ( slice_at [i] ki 1 ) BS )
            : V3 nn ( f32at3 kf 0 )
            : V3 dc ( f32at3 kf 6 )
            : i m ( slice_at [i] ki 2 )
            // several points of one face share a push: more than one round
            : ~ i turn ? == m 1 7 0
            ~ < turn 8 {
                : ~ i k 0
                ~ < k m {
                    : f came ( f32at kf + F_CAME k )
                    ? & < came - 0.0 least > ( f32at kf + F_TOP k ) 0.0 {
                        : V3 wb ( get3 c X_W )
                        : V3 rn @ V3 { ( f32at kf + F_X k ) ( f32at kf + + F_X 4 k ) ( f32at kf + + F_X 8 k ) }
                        : f vn + ( v3_dot nn ( v3_sub ( v3_add ( get3 c 0 ) ( v3_cross wb dc ) ) ( get3 a 0 ) ) ) ( v3_dot rn ( v3_sub wb ( get3 a X_W ) ) )
                        : f was ( f32at kf + F_PUSH k )
                        : f now ( f_max 0.0 - was * ( f32at kf + F_A ? == k 0 0 ? == k 1 4 ? == k 2 7 9 ) + vn * e came )
                        ( f32put kf + F_PUSH k now )
                        : f d - now was
                        : V3 p ( v3_scale nn d )
                        : V3 mo ( v3_scale rn d )
                        ( _pull a p mo -1.0 )
                        ( _pull c p ( v3_add mo ( v3_cross dc p ) ) 1.0 )
                    } {}
                    = k + k 1
                }
                = turn + turn 1
            }
        } {}
        = j + j 1
    }
}

// The pushes go back to the contacts, for the next step.
simd @ contacts_save Batch b → v {
    : i n / ( vec_len [i] . b ki ) KI
    : ( Slice f32 ) all ( slice_from_vec [f32] . b cf )
    : ~ i j 0
    ~ < j n {
        : ( Slice i ) ki ( slice_window [i] ( slice_from_vec [i] . b ki ) * KI j KI )
        : ( Slice f32 ) kf ( slice_window [f32] ( slice_from_vec [f32] . b kf ) * KF j KF )
        : i at ( slice_at [i] ki 3 )
        : f side ? != 0 & at << 1 40 -1.0 1.0
        : ( Slice f32 ) cf ( slice_window [f32] all * CF & at - << 1 40 1 CF )
        : i m ( slice_at [i] ki 2 )
        : V3 nn ( f32at3 kf 0 )
        : V3 t1 ( f32at3 kf 3 )
        ( f32put3 cf 3 ( v3_scale ( v3_mad ( v3_scale t1 ( f32at kf F_T1 ) ) ( v3_cross nn t1 ) ( f32at kf F_T2 ) ) side ) )
        ( f32put cf 6 ( f32at kf F_TW ) )
        ? > ( f32at kf F_ROLL ) 0.0 { ( f32put3 cf 7 ( v3_scale ( f32at3 kf F_RO ) side ) ) } {}
        : ~ f sum 0.0
        : ~ f came 0.0
        : ~ i k 0
        ~ < k m {
            ( f32put cf + 10 k ( f32at kf + F_PUSH k ) )
            = sum + sum ( f32at kf + F_TOP k )
            = came ( f_max came - 0.0 ( f32at kf + F_CAME k ) )
            = k + k 1
        }
        ( f32put cf 30 came )
        ( f32put cf 31 sum )
        = j + j 1
    }
}
