// flora/pine.nu — a Scots pine that grows year by year, shoot by shoot.
//
//   : PineTree p ( pine_grow ( pine_ways here 60.0 0.8 7 ) )      60 years, in a wood that is 0.8 closed
//   : Mesh m ( pine_mesh p paint 1 )
//
// The growth is that of LIGNUM (Perttunen, Sievänen, Nikinmaa, Salminen, Saarenmaa, Väkevä
// 1996: LIGNUM: a tree model based on simple structural units, Annals of Botany 77, 87–98);
// numbers in brackets are its equations. A tree is made of segments, a year's shoot each.
// Needles photosynthesise by the light that reaches them (4, 5, 7), all that lives respires
// (8), and what is left becomes shoots, wood and roots (2): how long the new shoots are (λ)
// is solved from that balance (3). How many buds a shoot has follows from its needles (9),
// how long its daughters grow from their light and order (10), how thick a segment is from
// the sapwood above it (16) and from what turned to heartwood (17, 22).
//
// The paper's model is for trees of some fifteen years. For old ones this adds: shade from
// needles above in the crown itself and from the wood around, a height that ends (no shoot is
// longer than the site lets the leader be), limbs that sink as they grow heavy, dead ones that
// stay for years and then break off, and shoots eaten by elk.
//
// Segments are kept as a structure of arrays, a parent always before its daughters: one way
// through gives places, the way back what each has above it.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/cmp.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `sprig.nu`
$ `species.nu`

// Table 1 of the paper.
: f PINE_AF 1.3  // needles on a new shoot's surface, kg/m²

: f PINE_AR 0.5  // roots for a kilogram of new needles

: f PINE_LR 100.0  // a new shoot's length to its radius

: f PINE_MF 0.2  // respiration of needles, a year

: f PINE_MR 0.24  // …of roots

: f PINE_MS 0.024  // …of sapwood

: f PINE_P0 4.6  // what needles make in full light, a year

: f PINE_Q 0.1  // how much shorter each order grows

: f PINE_SR 0.33  // roots that die in a year

: f PINE_SS 0.07  // sapwood that turns to heartwood

// Sievänen, Perttunen, Nikinmaa, Kaitaniemi 2008 (Functional Plant Biology 35, 964–975) for
// trees past their youth: half the needles on a shoot's surface.
: f PINE_AF_OLD 0.66

// …and where a limb joins, not all of its sapwood goes on (0.77 there; 0.9 gives trunks here
// the thickness that pines have).
: f PINE_PIPE 0.9

// What neither says: how much light a bud needs to open, the shortest shoot, how much shorter
// side shoots are, needles of a closed wood on a square metre, and how long shoots may get in
// a tree that hardly rises any more. Set so that height, girth and the crown's foot come out
// as those of pines on a lingonberry heath (tests/check.nu).
: f PINE_OPENS 0.29

: f PINE_LEAST 0.05

: f PINE_SIDE 0.66

: f PINE_WOOD 0.28

: f PINE_OLD_SHOOT 0.20

// How far those hold in a year of the tree's life.
@ __pine_grown i year → f { ^ ( f_smoothstep 12.0 30.0 # f year ) }

@ __pine_af i year → f { ^ ( f_lerp PINE_AF PINE_AF_OLD ( __pine_grown year ) ) }

: f PINE_RHO 200.0  // carbon in wood, kg/m³: half of its 400 (all masses here are carbon's)

: f PINE_XI 0.6  // heartwood in a new shoot

// Where and how it grows. `closed`: 0 alone, 1 in a dense wood of its age. `browsed`: how many
// winters elk eat its shoots.
: PineWays { Habitat site f years f closed i browsed i seed }

@ pine_ways Habitat site f years f closed i seed → PineWays { ^ @ PineWays { site years closed 0 seed } }

// The segments, number k of each list the same one's.
: PineTree {
    PineWays ways
    ( Vec i ) parent  // -1: the first
    ( Vec i ) order  // 1 the trunk, 2 its limbs, … (Gravelius)
    ( Vec i ) born  // the year
    ( Vec i ) died  // …and the one it died in, -1 while it lives
    ( Vec i ) limb  // the segment of order 2 it hangs on, -1 on the trunk
    ( Vec b ) tip  // may it still have daughters?
    ( Vec V3 ) from  // its foot, as it was before limbs sank
    ( Vec V3 ) dir
    ( Vec f ) len
    ( Vec f ) r  // radius, m
    ( Vec f ) rh  // …of its heartwood
    ( Vec f ) wf0  // the needles it had when new, kg
    ( Vec f ) as0  // the sapwood it had then, m²
    ( Vec f ) light  // the photosynthetic light ratio at it
    ( Vec f ) highs  // the tree's height after each year
    i year
    f roots
}

@ pine_segments PineTree p → i { ^ ( vec_len [i] . p parent ) }

@ pine_height PineTree p → f { : i n ( vec_len [f] . p highs ) ^ ? > n 0 ( vec_at [f] . p highs - n 1 ) 0.0 }

// (5): how much of full light's yield needles have under b kg of others on a square metre.
@ pine_light f b2 → f { ^ / 1.0 + 1.0 * 5.43 ( float_pow ( f_max 0.0 b2 ) 0.58 ) }

// Fig. 4: how long a shoot grows in that light, as a share.
@ pine_reach f ip → f { ^ ( f_clamp / - ip 0.06 0.94 0.0 1.0 ) }

// Fig. 3: buds beside the leading one, by the mother's needles in grams.
@ pine_buds f grams → i {
    ^ ? < grams 0.5 0 ? < grams 1.0 1 ? < grams 2.0 2 ? < grams 3.0 3 ? < grams 5.0 4 ? < grams 7.0 5 ? < grams 9.0 6 7
}

// Fig. 6: the share of its needles a segment still has at an age.
@ pine_kept i age → f { ^ ?? age { 0 → 1.0 1 → 0.9 2 → 0.7 3 → 0.5 4 → 0.3 _ → 0.0 } }

@ pine_needles PineTree p i k → f { ^ ? >= ( vec_at [i] . p died k ) 0 0.0 * ( vec_at [f] . p wf0 k ) ( pine_kept - . p year ( vec_at [i] . p born k ) ) }

@ __pine_push inout PineTree p i parent i order i limb V3 from V3 dir f len → v {
    : f r / len PINE_LR
    ( vec_push [i] . p parent parent ) ( vec_push [i] . p order order ) ( vec_push [i] . p born . p year ) ( vec_push [i] . p died -1 )
    ( vec_push [i] . p limb ? & == order 2 < limb 0 ( vec_len [i] . p limb ) limb )
    ( vec_push [b] . p tip T ) ( vec_push [V3] . p from from ) ( vec_push [V3] . p dir dir )
    ( vec_push [f] . p len len ) ( vec_push [f] . p r r ) ( vec_push [f] . p rh * r ( float_sqrt PINE_XI ) )
    ( vec_push [f] . p wf0 * * * ( __pine_af . p year ) 6.283185307 len r )
    ( vec_push [f] . p as0 * * * - 1.0 PINE_XI 3.14159265 r r )
    ( vec_push [f] . p light 1.0 )
}

@ pine_end PineTree p i k → V3 { ^ ( v3_mad ( vec_at [V3] . p from k ) ( vec_at [V3] . p dir k ) ( vec_at [f] . p len k ) ) }

// ── light ──

// What the wood around lets through at a height: its needles, half a kilogram on a square
// metre where it is closed, hang in the upper half of trees that are as high as this one.
// Trees stand as far from each other as their crowns are wide, some fifth of their height: beyond
// that it is as dark as in the others' crowns.
@ __pine_wood PineWays w f y f high f out → f {
    : f beside * . w closed ( f_smoothstep 0.7 1.6 / out + 0.35 * 0.105 high )
    ^ + * 0.55 beside * * PINE_WOOD . w closed ( f_smoothstep 0.0 0.62 - 1.0 / y ( f_max 1.0 high ) ) }

// The light at every segment: needles are summed from the top down in columns that widen
// a little on their way, the way light from a whole sky is lost.
@ __pine_shine inout PineTree p → v {
    : i n ( pine_segments p )
    : f high ( pine_height p )
    : ~ f reach 0.3
    : ~ i k 0
    ~ < k n { ? < ( vec_at [i] . p died k ) 0 { : V3 e ( pine_end p k ) = reach ( f_max reach ( f_max ( float_abs . e x ) ( float_abs . e z ) ) ) } {} = k + k 1 }
    : f cell ( f_max 0.16 / high 64.0 )
    : i wide ( min_i 40 + 3 * 2 # i / reach cell )
    : i up + 2 # i / high cell
    : f mid * 0.5 # f wide
    : ( Vec f ) mass ( vec_zeroed [f] * * wide wide up )
    : ( Vec i ) at ( vec_with_cap [i] n )
    = k 0
    ~ < k n {
        : V3 c ( v3_mad ( vec_at [V3] . p from k ) ( vec_at [V3] . p dir k ) * 0.5 ( vec_at [f] . p len k ) )
        : i x ( max_i 1 ( min_i - wide 2 # i + mid / . c x cell ) )
        : i z ( max_i 1 ( min_i - wide 2 # i + mid / . c z cell ) )
        : i y ( max_i 0 ( min_i - up 1 # i / . c y cell ) )
        : i q + * + * y wide z wide x
        ( vec_push [i] at q )
        : f w ( pine_needles p k )
        ? > w 0.0 { ( vec_put [f] mass q + ( vec_at [f] mass q ) / w * cell cell ) } {}
        = k + k 1
    }
    // over[q]: what is above cell q, kg/m²
    : ( Vec f ) over ( vec_zeroed [f] * * wide wide up )
    : i row * wide wide
    : ~ i y - up 2
    ~ >= y 0 {
        : ~ i z 1
        ~ < z - wide 1 {
            : ~ i x 1
            ~ < x - wide 1 {
                : i a + * + * + y 1 wide z wide x
                : f here + ( vec_at [f] over a ) ( vec_at [f] mass a )
                : f side + + + ( vec_at [f] over - a 1 ) ( vec_at [f] over + a 1 ) ( vec_at [f] over - a wide ) ( vec_at [f] over + a wide )
                ( vec_put [f] over - a row + * 0.68 here * 0.08 side )
                = x + x 1
            }
            = z + z 1
        }
        = y - y 1
    }
    = k 0
    ~ < k n {
        ? < ( vec_at [i] . p died k ) 0 {
            : i q ( vec_at [i] at k )
            : V3 e ( pine_end p k )
            : f own + ( vec_at [f] over q ) * 0.35 ( vec_at [f] mass q )
            ( vec_put [f] . p light k ( pine_light + own ( __pine_wood . p ways . e y high ( float_sqrt + * . e x . e x * . e z . e z ) ) ) )
        } {}
        = k + k 1
    }
}

// ── a year ──

// Limbs are not alike: some thrive, some lag, and that makes gaps and clouds in a crown.
@ __pine_vigour PineTree p i k → f {
    : i l ( vec_at [i] . p limb k )
    ^ ? < l 0 1.0 ( f_lerp 0.55 1.30 ( rand_u01 + . . p ways seed 88 l ) )
}

// Where the leader is gone, the highest shoot that lives takes its place: what led to it is
// trunk from now on, and what hangs on that, limbs. What is left of the old trunk above the
// fork is a limb, too.
@ __pine_leader inout PineTree p → v {
    : i n ( pine_segments p )
    : ~ i best -1
    : ~ f high -1.0
    : ~ i k 0
    ~ < k n {
        ? & ( vec_at [b] . p tip k ) < ( vec_at [i] . p died k ) 0 {
            ? == 1 ( vec_at [i] . p order k ) { ^ } {}
            : f y . ( pine_end p k ) y
            ? > y high { = high y = best k } {}
        } {}
        = k + k 1
    }
    ? < best 0 { ^ } {}
    : ( Vec b ) leads ( vec_zeroed [b] n )
    : ( Vec i ) was ( vec_clone [i] . p order )
    = k best
    ~ & >= k 0 > ( vec_at [i] was k ) 1 { ( vec_put [b] leads k T ) = k ( vec_at [i] . p parent k ) }
    : i fork k
    : ( Vec b ) passed ( vec_zeroed [b] n )
    = k 0
    ~ < k n {
        : i up ( vec_at [i] . p parent k )
        ? ( vec_at [b] leads k ) { ( vec_put [i] . p order k 1 ) ( vec_put [i] . p limb k -1 ) } {
            ? & & >= up 0 == ( vec_at [i] was k ) 1 | == up fork ( vec_at [b] passed up ) {
                ( vec_put [b] passed k T )
                ( vec_put [i] . p order k 2 )
                ( vec_put [i] . p limb k ? == up fork k ( vec_at [i] . p limb up ) )
            } {}
            ? & >= up 0 > ( vec_at [i] was k ) 1 {
                : i order + ( vec_at [i] . p order up ) ? > ( vec_at [i] was k ) ( vec_at [i] was up ) 1 ? ( vec_at [b] leads up ) 1 0
                ( vec_put [i] . p order k order )
                ( vec_put [i] . p limb k ? == 2 order ? == 1 ( vec_at [i] . p order up ) k ( vec_at [i] . p limb up ) ( vec_at [i] . p limb up ) )
            } {}
        }
        = k + k 1
    }
}

// What new shoots of the length λ cost, with the wood below them and roots (2, 16, 18); and,
// where `keep`, the radii are made so. `share`: each shoot's length to λ, `mother`: whose it is.
@ __pine_cost inout PineTree p f lambda ( Vec i ) mother ( Vec f ) share ( Vec f ) most b keep → f {
    : i n ( pine_segments p )
    : ( Vec f ) above ( vec_zeroed [f] n )  // sapwood the daughters have, m²
    : ( Vec f ) widest ( vec_zeroed [f] n )  // …and the thickest of them: no mother is thinner
    : f pipe ( f_lerp 1.0 PINE_PIPE ( __pine_grown . p year ) )
    : f needles ( __pine_af . p year )
    : ~ f cost 0.0
    : ~ i j 0
    ~ < j ( vec_len [i] mother ) {
        : f len ( f_min ( vec_at [f] most j ) * lambda ( vec_at [f] share j ) )
        : f r / len PINE_LR
        : f area * * 3.14159265 r r
        : i m ( vec_at [i] mother j )
        ( vec_put [f] above m + ( vec_at [f] above m ) * - 1.0 PINE_XI area )
        ( vec_put [f] widest m ( f_max ( vec_at [f] widest m ) r ) )
        = cost + cost + * * area len PINE_RHO * * * + 1.0 PINE_AR needles 6.283185307 * len r
        = j + j 1
    }
    : ~ i k - n 1
    ~ >= k 0 {
        ? < ( vec_at [i] . p died k ) 0 {
            : f r0 ( vec_at [f] . p r k )
            : f h0 ( vec_at [f] . p rh k )
            : f sap * 3.14159265 - * r0 r0 * h0 h0
            : f lost * PINE_SS sap
            : f core + * * 3.14159265 h0 h0 lost
            : f own * ( pine_kept + 1 - . p year ( vec_at [i] . p born k ) ) ( vec_at [f] . p as0 k )
            : f r1 ( f_max ( f_max r0 ( vec_at [f] widest k ) ) ( float_sqrt / + + ( vec_at [f] above k ) core own 3.14159265 ) )
            = cost + cost * * * 3.14159265 - * r1 r1 * r0 r0 ( vec_at [f] . p len k ) PINE_RHO
            : i up ( vec_at [i] . p parent k )
            ? >= up 0 { ( vec_put [f] widest up ( f_max ( vec_at [f] widest up ) r1 ) ) ( vec_put [f] above up + ( vec_at [f] above up ) * ? != ( vec_at [i] . p order k ) ( vec_at [i] . p order up ) pipe 1.0 - * * 3.14159265 r1 r1 core ) } {}
            ? keep { ( vec_put [f] . p r k r1 ) ( vec_put [f] . p rh k ( f_min r1 ( float_sqrt / core 3.14159265 ) ) ) } {}
        } {}
        = k - k 1
    }
    ^ cost
}

// Where the daughters of segment k go: the first goes on, the others stand around it, some
// 50° from it. The trunk rises; a limb comes to lie a little above level, and what grows from
// it keeps to its sides, so that it becomes a plate.
@ __pine_way PineTree p inout Luck l i k i j i of f turn → V3 {
    : V3 d ( vec_at [V3] . p dir k )
    : i order ( vec_at [i] . p order k )
    : V3 up ( v3 0.0 1.0 0.0 )
    ? & == j 0 == order 1 { ^ ( v3_unit ( v3_add d @ V3 { ( luck l -0.03 0.03 ) ? < . d y 0.93 0.75 0.12 ( luck l -0.03 0.03 ) } ) ) } {}
    ? == j 0 {
        : V3 flat ( v3_unit_or ( v3 . d x 0.0 . d z ) ( v3 1.0 0.0 0.0 ) )
        : V3 level @ V3 { . flat x ( luck l 0.18 0.60 ) . flat z }
        : V3 stray @ V3 { ( luck l -0.22 0.22 ) ( luck l -0.12 0.12 ) ( luck l -0.22 0.22 ) }
        ^ ( v3_unit ( v3_add ( v3_lerp d ( v3_unit level ) 0.22 ) stray ) )
    } {}
    ? == order 1 {
        : f a * 0.0174533 + + turn / * 360.0 # f - j 1 # f - of 1 ( luck l -14.0 14.0 )
        : f out * 0.0174533 ( luck l 44.0 62.0 )
        ^ ( v3_unit @ V3 { * ( float_sin out ) ( float_cos a ) ( float_cos out ) * ( float_sin out ) ( float_sin a ) } )
    } {}
    : V3 side ( v3_unit_or ( v3_cross d up ) ( v3 1.0 0.0 0.0 ) )
    : f to ? == & + j k 1 0 1.0 -1.0
    : f a * 0.0174533 ( luck l 36.0 58.0 )
    : V3 e ( v3_add ( v3_scale d ( float_cos a ) ) ( v3_scale side * to ( float_sin a ) ) )
    ^ ( v3_unit ( v3_add e @ V3 { 0.0 ( luck l -0.08 0.34 ) 0.0 } ) )
}

// Segments that have neither needles nor a daughter alive die; what has been dead long breaks
// off (`pine_mesh` leaves a stub of it).
@ __pine_die inout PineTree p → v {
    : i n ( pine_segments p )
    : ( Vec b ) alive ( vec_zeroed [b] n )
    : ~ i k - n 1
    ~ >= k 0 {
        ? < ( vec_at [i] . p died k ) 0 {
            : i age - . p year ( vec_at [i] . p born k )
            ? | ( vec_at [b] alive k ) < age 5 { : i up ( vec_at [i] . p parent k ) ? >= up 0 { ( vec_put [b] alive up T ) } {} } { ( vec_put [i] . p died k . p year ) }
        } {}
        = k - k 1
    }
}

// Elk bite off what is new and stands between a knee and a head and a half; a side shoot then
// leads, where the leader is gone.
@ __pine_eaten inout PineTree p inout Luck l → v {
    : ~ i k 0
    ~ < k ( pine_segments p ) {
        ? & == ( vec_at [i] . p born k ) . p year < ( vec_at [i] . p died k ) 0 {
            : f y . ( pine_end p k ) y
            ? & & > y 0.5 < y 2.9 < ( luck l 0.0 1.0 ) 0.88 {
                ( vec_put [i] . p died k . p year )
                ( vec_put [f] . p len k * 0.18 ( vec_at [f] . p len k ) )
            } {}
        } {}
        = k + k 1
    }
}

@ __pine_year inout PineTree p inout Luck l f rise → v {
    ( __pine_shine p )
    : i n ( pine_segments p )
    // (4, 7) less (8)
    : ~ f gain * -1.0 * PINE_MR . p roots
    : ~ i k 0
    ~ < k n {
        ? < ( vec_at [i] . p died k ) 0 {
            : f w ( pine_needles p k )
            : f r ( vec_at [f] . p r k )
            : f h ( vec_at [f] . p rh k )
            : f sap * * * 3.14159265 - * r r * h h ( vec_at [f] . p len k ) PINE_RHO
            = gain + gain - * w - * PINE_P0 ( vec_at [f] . p light k ) PINE_MF * PINE_MS sap
        } {}
        = k + k 1
    }
    // the buds that open, and how long each grows to λ
    : ( Vec i ) mother ( vec_new [i] )
    : ( Vec i ) which ( vec_new [i] )
    : ( Vec i ) of ( vec_new [i] )
    : ( Vec f ) share ( vec_new [f] )
    : ( Vec f ) most ( vec_new [f] )
    : f high ( pine_height p )
    = k 0
    ~ < k n {
        ? & ( vec_at [b] . p tip k ) < ( vec_at [i] . p died k ) 0 {
            : i order ( vec_at [i] . p order k )
            : f ip ( vec_at [f] . p light k )
            // (the further water has to go along a limb, the weaker it grows: crowns in the open
            // are some third as wide as the tree is high)
            : V3 e ( pine_end p k )
            : f out ( float_sqrt + * . e x . e x * . e z . e z )
            : f fl * * ( pine_reach ip ) ( __pine_vigour p k ) - 1.0 ( f_smoothstep 0.45 1.15 / out + 0.45 * 0.17 high )
            // (a pine wants light: where there is little its buds stay shut)
            ? | == order 1 > ip PINE_OPENS {
                : i side ( pine_buds * 1000.0 ( vec_at [f] . p wf0 k ) )
                : i all + 1 ? == order 1 ( max_i 3 side ) ( min_i ? == order 2 3 ? == order 3 2 ? == order 4 1 0 side )
                : ~ i j 0
                ~ < j all {
                    : i w ? == j 0 order + order 1
                    : f s ? == w 1 1.0 * ? > w 3 0.7 1.0 * - 1.0 * PINE_Q # f - w 1 fl
                    ? & > s 0.0 <= w 6 { ( vec_push [i] mother k ) ( vec_push [i] which j ) ( vec_push [i] of all ) ( vec_push [f] share * s ? == j 0 1.0 ( luck l PINE_SIDE + 0.3 PINE_SIDE ) ) ( vec_push [f] most ? | == w 1 > . e y - high 0.25 rise 10.0 ) } {}
                    = j + j 1
                }
            } {}
            ( vec_put [b] . p tip k F )
        } {}
        = k + k 1
    }
    // (3): λ by halving. The leader, and what stands beside it, is no longer than the site lets
    // it be: in an old pine the others go on, and its crown grows round
    : f top ( f_max rise PINE_OLD_SHOOT )
    : ~ f lo 0.0
    : ~ f hi top
    ? > ( __pine_cost p top mother share most F ) gain {
        : ~ i step 0
        ~ < step 14 {
            : f m * 0.5 + lo hi
            ? > ( __pine_cost p m mother share most F ) gain { = hi m } { = lo m }
            = step + step 1
        }
    } { = lo top }
    // (a tree that has nothing left still puts out short shoots, from what it stored)
    : f lambda ( f_max lo ( f_min 0.03 top ) )
    : f _c ( __pine_cost p lambda mother share most T )
    = . p year + . p year 1
    : ~ f leaves 0.0
    : ~ f turn 0.0
    = k 0
    ~ < k ( vec_len [i] mother ) {
        : i m ( vec_at [i] mother k )
        ? == 0 ( vec_at [i] which k ) { = turn ( luck l 0.0 360.0 ) } {}
        : f len ( f_min ( vec_at [f] most k ) * lambda ( vec_at [f] share k ) )
        ? | > len PINE_LEAST & == 0 ( vec_at [i] which k ) == 1 ( vec_at [i] . p order m ) {
            : i order ( vec_at [i] . p order m )
            : V3 d ( __pine_way p l m ( vec_at [i] which k ) ( vec_at [i] of k ) turn )
            ( __pine_push p m ? == 0 ( vec_at [i] which k ) order + order 1 ( vec_at [i] . p limb m ) ( pine_end p m ) d len )
            = leaves + leaves ( vec_at [f] . p wf0 - ( pine_segments p ) 1 )
        } {}
        = k + k 1
    }
    // (18–20)
    = . p roots + * . p roots - 1.0 PINE_SR * PINE_AR leaves
    ( __pine_die p )
    ( vec_push [f] . p highs ( __pine_top p ) )
}

// How high the highest shoot that lives reaches, m.
@ __pine_top PineTree p → f {
    : ~ f top 0.0
    : ~ i k 0
    ~ < k ( pine_segments p ) { ? < ( vec_at [i] . p died k ) 0 { = top ( f_max top . ( pine_end p k ) y ) } {} = k + k 1 }
    ^ top
}

@ pine_grow PineWays w → PineTree {
    : ~ Luck l ( luck_new + . w seed 9100 )
    : ~ PineTree p @ PineTree {
        w ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [b] ) ( vec_new [V3] ) ( vec_new [V3] )
        ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) ( vec_new [f] ) 0 0.0
    }
    : TreeKind kind ( tree_species PINE )
    ( __pine_push p -1 1 -1 ( v3_zero ) ( v3 0.0 1.0 0.0 ) 0.10 )
    = . p roots * PINE_AR ( vec_at [f] . p wf0 0 )
    ( vec_push [f] . p highs 0.10 )
    : i years # i . w years
    : ~ i y 0
    ~ < y years {
        // how much the site lets a pine of that age rise
        : f rise * 1.25 - ( tree_high kind . w site # f + y 2 ) ( tree_high kind . w site # f + y 1 )
        ( __pine_year p l ( f_max 0.03 * rise ( luck l 0.85 1.15 ) ) )
        ? & < y + 4 . w browsed >= y 4 {
            ( __pine_eaten p l )
            ( __pine_leader p )
            ( vec_put [f] . p highs - ( vec_len [f] . p highs ) 1 ( __pine_top p ) )
        } {}
        = y + y 1
    }
    ^ p
}

// The same pine `since` years after it died: needles and thin limbs are gone, the trunk stands.
@ pine_dead PineTree p0 i since → PineTree {
    : ~ PineTree p ( mem_dup p0 )
    : ~ i k 0
    ~ < k ( pine_segments p ) { ? < ( vec_at [i] . p died k ) 0 { ( vec_put [i] . p died k . p year ) } {} = k + k 1 }
    = . p year + . p year since
    ^ p
}

// A trunk that has lost its bark and stood in the sun for a hundred years: silver, with dark
// cracks that wind up along it.
@ pine_weathered Part o i seed → v {
    : ~ i k 0
    ~ < k ( part_vertices o ) {
        : V3 at ( at3 . o pos k )
        : f turn ( float_atan2 . at z . at x )
        : f crack ( f_smoothstep 0.10 0.34 ( fbm3 seed ( v3 * 2.6 ( float_cos + turn * 0.35 . at y ) * 0.55 . at y * 2.6 ( float_sin + turn * 0.35 . at y ) ) 3 2.1 0.55 ) )
        : V3 c ( v3_scale ( v3_lerp ( v3 0.34 0.325 0.30 ) ( v3 0.115 0.098 0.082 ) * 0.8 crack ) + 1.0 * 0.25 ( fbm3 + seed 5 ( v3_mul at ( v3 9.0 2.0 9.0 ) ) 2 2.0 0.5 ) )
        ( vec_put [f32] . o col * 4 k # f32 . c x ) ( vec_put [f32] . o col + * 4 k 1 # f32 . c y ) ( vec_put [f32] . o col + * 4 k 2 # f32 . c z )
        = k + k 1
    }
}

// ── how it looks ──

// Limbs sink as they grow old and heavy: by how much, in radians, the one that begins with
// segment k has turned down about its foot.
@ __pine_sinks PineTree p i k → f {
    : f age # f - . p year ( vec_at [i] . p born k )
    ^ * 0.42 ( f_smoothstep 4.0 50.0 age )
}

@ __pine_turned V3 v V3 axis f a → V3 {
    : f c ( float_cos a )
    : f s ( float_sin a )
    ^ ( v3_add ( v3_add ( v3_scale v c ) ( v3_scale ( v3_cross axis v ) s ) ) ( v3_scale axis * ( v3_dot axis v ) - 1.0 c ) )
}

// Where a place of segment k is once its limb has sunk.
@ __pine_at PineTree p i k V3 q → V3 {
    : i l ( vec_at [i] . p limb k )
    ? < l 0 { ^ q } {}
    : V3 foot ( vec_at [V3] . p from l )
    : V3 d ( vec_at [V3] . p dir l )
    : V3 flat ( v3_unit_or ( v3 . d x 0.0 . d z ) ( v3 1.0 0.0 0.0 ) )
    : V3 axis ( v3_cross flat ( v3 0.0 1.0 0.0 ) )
    // (turning about `axis` by a negative angle takes `flat` down)
    ^ ( v3_add foot ( __pine_turned ( v3_sub q foot ) axis - 0.0 ( __pine_sinks p l ) ) )
}

// How much of a dead segment is left: 1 all of it, between a stub, 0 nothing.
@ __pine_left PineTree p i k → f {
    : i died ( vec_at [i] . p died k )
    ? < died 0 { ^ 1.0 } {}
    : f since # f - . p year died
    : f r ( vec_at [f] . p r k )
    : f stands + 3.0 * 900.0 r
    ? < since stands { ^ 1.0 } {}
    ? & == 2 ( vec_at [i] . p order k ) < since * 2.6 stands { ^ ( f_min 1.0 / 0.16 ( f_max 0.02 ( vec_at [f] . p len k ) ) ) } {}
    ^ 0.0
}

// The bark at height y of a trunk of that age: plates below, thin, flaking and orange above.
@ pine_bark i seed V3 at f y f high f years → V3 {
    : f up * high * 0.62 ( f_smoothstep 8.0 75.0 years )
    : f thin ( f_smoothstep * 0.55 up * 1.10 + up 0.4 + y * * 0.12 high ( fbm3 seed ( v3_scale at 2.4 ) 2 2.0 0.5 ) )
    : f crack ( f_smoothstep 0.02 0.26 ( float_abs ( fbm3 + seed 3 ( v3_mul at ( v3 17.0 4.2 17.0 ) ) 3 2.2 0.55 ) ) )
    : f fine ( fbm3 + seed 5 ( v3_mul at ( v3 34.0 12.0 34.0 ) ) 3 2.1 0.55 )
    // plates are red-brown on their faces and grey at their edges, cracks nearly black
    : V3 plate ( v3_lerp ( v3 0.150 0.125 0.108 ) ( v3 0.215 0.120 0.078 ) ( f_smoothstep -0.15 0.30 + fine * 0.4 - crack 0.6 ) )
    : V3 thick ( v3_lerp ( v3 0.050 0.040 0.034 ) plate crack )
    : V3 flakes ( v3_scale ( v3_lerp ( v3 0.33 0.150 0.062 ) ( v3 0.42 0.225 0.105 ) ( f_smoothstep -0.1 0.35 fine ) ) + 1.0 * 0.35 fine )
    ^ ( v3_lerp ? < years 12.0 ( v3_scale ( v3 0.205 0.150 0.095 ) + 1.0 * 0.4 fine ) thick flakes ? < years 12.0 0.0 thin )
}

// The trunk: one tube through its segments, thicker for a hand's breadth where whorls were.
@ __pine_trunk PineTree p inout Part o i around f rows b rough → v {
    : f years # f . p year
    : i seed . . p ways seed
    : f high ( pine_height p )
    // (a dead one stands as it was)
    : ~ b gone T
    ~ d . p died { ? < d 0 { = gone F } {} }
    : ~ f y0 0.0
    : i v0 ( part_vertices o )
    : ~ i row 0
    : ~ i k 0
    ~ < k ( pine_segments p ) {
        ? & == 1 ( vec_at [i] . p order k ) | gone < ( vec_at [i] . p died k ) 0 {
            : V3 a ( vec_at [V3] . p from k )
            : V3 d ( vec_at [V3] . p dir k )
            : f len ( vec_at [f] . p len k )
            : f r0 ( vec_at [f] . p r k )
            : ~ f r1 * 0.9 r0
            : ~ i q + k 1
            ~ < q ( min_i ( pine_segments p ) + k 4000 ) { ? & == k ( vec_at [i] . p parent q ) == 1 ( vec_at [i] . p order q ) { = r1 ( vec_at [f] . p r q ) = q 1000000000 } { = q + q 1 } }
            : i n ( max_i ? & < rows 2.0 > . p year 2 1 2 # i ( float_floor + 0.5 * rows len ) )
            : ~ i j 0
            ~ < j n {
                : f t / # f j # f n
                : V3 c ( v3_mad a d * len t )
                : f off * len ( f_min t - 1.0 t )
                : f knot * 0.10 ( float_exp * -1.0 / * off off 0.0016 )
                : f r * ( f_lerp r0 r1 t ) + 1.0 knot
                : ~ i s 0
                ~ <= s around {
                    : f an * 6.283185307179586 / # f % s around # f around
                    : V3 u @ V3 { ( float_cos an ) 0.0 - 0.0 ( float_sin an ) }
                    : V3 at ( v3_mad ( v3 0.0 . c y 0.0 ) u r )
                    : f foot * 0.38 * ( float_exp * -2.6 . c y ) + 0.45 ( f_max 0.0 ( noise3 + seed 9 ( v3_scale u 1.7 ) ) )
                    : f old * ( f_smoothstep 20.0 80.0 years ) - 1.0 ( f_smoothstep * 0.35 high * 0.62 high . c y )
                    : f deep ? rough * * 0.22 old - ( f_smoothstep 0.0 0.24 ( float_abs ( fbm3 + seed 3 ( v3_mul at ( v3 17.0 4.2 17.0 ) ) 3 2.2 0.55 ) ) ) 0.6 0.0
                    ( push3 . o pos ( v3_mad ( v3_sub c ( v3 0.0 ? & == k 0 == j 0 0.4 0.0 0.0 ) ) u * r + 1.0 + foot deep ) )
                    ( push3 . o nrm u )
                    // (where limbs were, the bark is grey and rough)
                    ( push3 . o col ( v3_scale ( pine_bark seed at . c y high years ) - 1.0 * 3.5 knot ) )
                    ( vec_push [f32] . o col # f32 1.0 )
                    ? & > row 0 < s around { : i e + v0 + * - row 1 + around 1 s ( part_quad o e + e 1 + + e around 2 + + e around 1 ) } {}
                    = s + s 1
                }
                = row + row 1
                = j + j 1
            }
        } {}
        = k + k 1
    }
}

: PinePaint { i bark i twig i green }

@ pine_paint inout Scene sc → PinePaint {
    : i b2 ( scene_material sc ( material_new `bark` ( v3_all 1.0 ) 0.0 0.9 ) )
    : i t ( scene_material sc ( material_new `twig` ( v3_all 1.0 ) 0.0 0.85 ) )
    : i g ( scene_material sc ( leaf_material `green` ( v3_all 1.0 ) 0.22 ( v3 1.2 1.3 0.7 ) 0.5 ) )
    ^ @ PinePaint { b2 t g }
}

// How much of the tree is drawn: sides and rings (a metre) of the trunk, limbs from what
// radius on, and needles: `needles` every one, else blades, no more triangles than `most`.
: PineLook { i around f rows b rough f least b needles i most }

@ pine_look_near → PineLook { ^ @ PineLook { 48 60.0 T 0.0 T 0 } }

@ pine_look_game → PineLook { ^ @ PineLook { 10 4.0 F 0.0032 F 18000 } }

@ pine_look_far → PineLook { ^ @ PineLook { 5 1.0 F 0.012 F 4400 } }

@ pine_mesh PineTree p PinePaint c PineLook w → Mesh {
    : i seed . . p ways seed
    : ~ Luck l ( luck_new + seed 9300 )
    : ~ Part bark ( part_new . c bark )
    : ~ Part wood ( part_new . c twig )
    : ~ Part green ( part_new . c green )
    ( __pine_trunk p bark . w around . w rows . w rough )
    : i n ( pine_segments p )
    // (of a high tree one sees less of what is thin)
    : f thin * . w least ( f_clamp / ( pine_height p ) 9.0 1.0 2.2 )
    : ~ i shoots 0
    : ~ i k 0
    ~ < k n { ? > ( pine_needles p k ) 0.0 { = shoots + shoots 1 } {} = k + k 1 }
    : f share ? . w needles 1.0 ( f_min 1.0 / # f . w most * 4.0 # f ( max_i 1 shoots ) )
    : f grow ( f_min 3.0 ( float_sqrt / 1.0 share ) )
    // (brushes that may still be drawn, and the shoots they are for: as many of these as of
    // those, all the way up)
    : ~ f room / # f . w most 4.0
    : ~ f rest # f shoots
    = k 0
    ~ < k n {
        : f odds / room ( f_max 1.0 rest )
        : ~ f spent ? > ( pine_needles p k ) 0.0 ( f_min 1.0 odds ) 0.0
        : i order ( vec_at [i] . p order k )
        : f left ( __pine_left p k )
        ? > left 0.0 {
            : V3 from ( vec_at [V3] . p from k )
            : V3 a ( __pine_at p k from )
            // (this year's shoots stand up like candles; they lie down in their second summer)
            : V3 d0 ( vec_at [V3] . p dir k )
            : V3 way ? & == ( vec_at [i] . p born k ) . p year > ( vec_at [i] . p order k ) 1 ( v3_unit ( v3_add d0 ( v3 0.0 0.95 0.0 ) ) ) d0
            : V3 e ( __pine_at p k ( v3_mad from way * left ( vec_at [f] . p len k ) ) )
            : f r ( vec_at [f] . p r k )
            : i age - . p year ( vec_at [i] . p born k )
            : b dead >= ( vec_at [i] . p died k ) 0
            // (near by a limb is drawn to its end, thin as that is)
            ? & > order 1 | >= r thin & & < . w least 0.01 == order 2 >= r * 0.3 thin {
                : i v ( part_vertices wood )
                ( stick wood a e r * ? dead 0.7 0.86 r ? >= . w least 0.005 ? > r 0.05 4 3 ? > r 0.03 6 ? > r 0.008 4 3 )
                // young shoots are straw-coloured, limbs orange, dead ones grey
                ( paint_from wood v ? dead ( v3 0.155 0.140 0.125 ) ( v3_scale ( v3_lerp ( v3 0.22 0.155 0.085 ) ( v3 0.27 0.135 0.065 ) ( f_smoothstep 2.0 14.0 # f age ) ) ( luck l 0.8 1.15 ) ) )
            } {}
            // (near by, no needles without the limb that carries them; from afar limbs are not missed)
            : i rig ( vec_at [i] . p limb k )
            ? & > ( pine_needles p k ) 0.0 | < rig 0 | >= . w least 0.005 >= ( vec_at [f] . p r rig ) * 0.6 thin {
                : i v ( part_vertices green )
                : V3 d ( v3_unit_or ( v3_sub e a ) ( v3 0.0 1.0 0.0 ) )
                : f len ( v3_dist a e )
                : Arm arm ( arm_of a d ( v3 0.0 1.0 0.0 ) )
                ? . w needles {
                    // pairs all round the shoot, some six to a centimetre of it, fewer when old
                    : i pairs # i * * * 1000.0 len ( pine_kept age ) ? == order 1 1.4 1.0
                    : ~ i j 0
                    ~ < j pairs {
                        : f u / + # f j ( luck l 0.0 1.0 ) # f pairs
                        : V3 h ( arm_dir arm ( f_lerp ? == age 0 34.0 58.0 22.0 u ) * 137.5 # f j )
                        : V3 q ( v3_mad a d * len u )
                        : V3 x ( v3_unit_or ( v3_cross h d ) . arm side )
                        : f long * ? == age 0 0.044 0.055 ( luck l 0.8 1.15 )
                        ( needle green q ( v3_unit ( v3_mad h x 0.10 ) ) x long 0.0016 )
                        ( needle green q ( v3_unit ( v3_mad h x -0.10 ) ) x long 0.0016 )
                        = j + j 1
                    }
                } {
                    : b drawn & < ( luck l 0.0 1.0 ) odds >= room 1.0
                    = spent ? drawn 1.0 0.0
                    ? drawn {
                        // two blades across each other, as wide as the needles reach
                        : V3 f0 ( v3_mad a d * -0.02 grow )
                        : V3 f1 ( v3_mad e d * 0.045 grow )
                        : V3 mid ( v3_lerp f0 f1 0.5 )
                        : V3 g0 ( v3_lerp mid f0 ( f_min 2.2 grow ) )
                        : V3 g1 ( v3_lerp mid f1 ( f_min 2.2 grow ) )
                        : f wide * 0.080 grow
                        ( blade green g0 g1 . arm side . arm up wide 0.55 0.0 )
                        ( blade green g0 g1 . arm up . arm side wide 0.55 0.0 )
                    } {}
                }
                // this year's are bright, the oldest yellow a little before they fall
                : V3 young ( v3 0.085 0.128 0.034 )
                : V3 full ( v3 0.044 0.080 0.036 )
                ( paint_from green v ( v3_scale ? == age 0 ( v3_lerp young full 0.35 ) ? >= age 3 ( v3_lerp full ( v3 0.12 0.105 0.03 ) 0.3 ) full ( luck l 0.82 1.18 ) ) )
            } {}
        } {}
        ? > ( pine_needles p k ) 0.0 { = room - room spent = rest - rest 1.0 } {}
        = k + k 1
    }
    : ~ Mesh m ( mesh_new `Pinus sylvestris` )
    ( vec_push [Part] . m parts bark )
    ? > ( part_triangles wood ) 0 { ( vec_push [Part] . m parts wood ) } {}
    ? > ( part_triangles green ) 0 { ( vec_push [Part] . m parts green ) } {}
    ^ m
}
