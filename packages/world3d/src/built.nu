// world3d/built.nu — what people built in the woods, in few triangles: an open hut of logs, a
// lean-to with its fire, a boat that rots, boards to walk on over wet ground, a tent, and logs by a road.
//
// Each stands on y = 0 and looks along +z.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `deps/flora/src/sprig.nu`

// Four corners seen from the side their order turns left on, with their own normal and colour.
@ __face inout Part o V3 a V3 b2 V3 c V3 d V3 col → v {
    : i v ( part_vertices o )
    : V3 n ( v3_unit_or ( v3_cross ( v3_sub b2 a ) ( v3_sub d a ) ) ( v3 0.0 1.0 0.0 ) )
    ( push3 . o pos a ) ( push3 . o pos b2 ) ( push3 . o pos c ) ( push3 . o pos d )
    : ~ i k 0
    ~ < k 4 { ( push3 . o nrm n ) = k + k 1 }
    ( part_tri o v + v 1 + v 2 ) ( part_tri o v + v 2 + v 3 )
    ( paint_from o v col )
}

// A box: its middle, half its sides along x, y and z of a frame that is turned to (x, y).
@ __slab inout Part o V3 at V3 x V3 y V3 z0 V3 col → v {
    // (the frame is right-handed, so that every side looks out)
    : V3 z ? < ( v3_dot ( v3_cross x y ) z0 ) 0.0 ( v3_scale z0 -1.0 ) z0
    : ~ i k 0
    ~ < k 6 {
        : V3 n ?? k { 0 → x 1 → ( v3_scale x -1.0 ) 2 → y 3 → ( v3_scale y -1.0 ) 4 → z _ → ( v3_scale z -1.0 ) }
        : V3 u ?? k { 0 → y 1 → z 2 → z 3 → x 4 → x _ → y }
        : V3 w ?? k { 0 → z 1 → y 2 → x 3 → z 4 → y _ → x }
        : V3 m ( v3_add at n )
        ( __face o ( v3_sub ( v3_sub m u ) w ) ( v3_sub ( v3_add m u ) w ) ( v3_add ( v3_add m u ) w ) ( v3_add ( v3_sub m u ) w ) col )
        = k + k 1
    }
}

@ __box inout Part o f x0 f y0 f z0 f x1 f y1 f z1 V3 col → v {
    ( __slab o ( v3 * 0.5 + x0 x1 * 0.5 + y0 y1 * 0.5 + z0 z1 ) ( v3 * 0.5 - x1 x0 0.0 0.0 ) ( v3 0.0 * 0.5 - y1 y0 0.0 ) ( v3 0.0 0.0 * 0.5 - z1 z0 ) col )
}

// A log with its two sawn ends.
@ __log inout Part o inout Luck l V3 a V3 b2 f r V3 col → v {
    : i v ( part_vertices o )
    : V3 own ( v3_scale col ( luck l 0.78 1.18 ) )
    ( stick o a b2 r * r 0.96 8 )
    ( paint_from o v own )
    : V3 d ( v3_unit ( v3_sub b2 a ) )
    : V3 x ( v3_basis_x d )
    : V3 y ( v3_cross d x )
    : ~ i e 0
    ~ < e 2 {
        : V3 c ? == e 0 a b2
        : f s ? == e 0 -1.0 1.0
        : i m ( part_vertices o )
        ( push3 . o pos c )
        ( push3 . o nrm ( v3_scale d s ) )
        : ~ i k 0
        ~ <= k 8 {
            : f t * 6.283185307179586 / # f % k 8 8.0
            ( push3 . o pos ( v3_mad ( v3_mad c x * r ( float_cos t ) ) y * r ( float_sin t ) ) )
            ( push3 . o nrm ( v3_scale d s ) )
            ? > k 0 { ? == e 1 { ( part_tri o m + m k + + m k 1 ) } { ( part_tri o m + + m k 1 + m k ) } } {}
            = k + k 1
        }
        ( paint_from o m ( v3_scale ( v3 0.185 0.125 0.070 ) ( luck l 0.8 1.1 ) ) )
        = e + e 1
    }
}

@ __old_log → V3 { ^ @ V3 { 0.118 0.092 0.066 } }

@ __old_board → V3 { ^ @ V3 { 0.128 0.108 0.084 } }

@ __charred → V3 { ^ @ V3 { 0.030 0.026 0.022 } }

// Walls of logs, `wide` by `deep`, `rows` high, with a door of `door` m in the front where that is
// not 0. They cross at the corners.
@ __walls inout Part o inout Luck l f wide f deep i rows f door → v {
    : f r 0.124
    : f hx * 0.5 wide
    : f hz * 0.5 deep
    : ~ i k 0
    ~ < k rows {
        : f y + 0.14 * * 2.0 r # f k
        // (every second wall's logs lie half a log higher)
        : f up + y r
        ( __log o l ( v3 - 0.0 hx y - 0.0 + hz 0.22 ) ( v3 - 0.0 hx y + hz 0.22 ) r ( __old_log ) )
        ( __log o l ( v3 hx y - 0.0 + hz 0.22 ) ( v3 hx y + hz 0.22 ) r ( __old_log ) )
        ( __log o l ( v3 - 0.0 + hx 0.22 up - 0.0 hz ) ( v3 + hx 0.22 up - 0.0 hz ) r ( __old_log ) )
        ? & > door 0.0 < up 1.95 {
            ( __log o l ( v3 - 0.0 + hx 0.22 up hz ) ( v3 * -0.5 door up hz ) r ( __old_log ) )
            ( __log o l ( v3 * 0.5 door up hz ) ( v3 + hx 0.22 up hz ) r ( __old_log ) )
        } { ( __log o l ( v3 - 0.0 + hx 0.22 up hz ) ( v3 + hx 0.22 up hz ) r ( __old_log ) ) }
        = k + k 1
    }
}

// An open hut, 4.4 m by 5.2, with a porch: the door stands open, and inside are a bunk, a stove,
// a table and a bench.
@ built_hut i seed → Mesh {
    : ~ Part o ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9800 )
    : f wide 4.4
    : f deep 5.2
    : i rows 10
    : f eaves + 0.20 * 0.22 # f rows
    : f ridge + eaves 1.25
    ( __walls o l wide deep rows 0.95 )
    // gables, each log shorter than the one below
    : ~ i k 0
    ~ < k 6 {
        : f y + + eaves 0.02 * 0.215 # f k
        : f half * * 0.5 wide - 1.0 / - y - eaves 0.06 1.30
        ? > half 0.12 {
            ( __log o l ( v3 - 0.0 half y * -0.5 deep ) ( v3 half y * -0.5 deep ) 0.11 ( __old_log ) )
            ( __log o l ( v3 - 0.0 half y * 0.5 deep ) ( v3 half y * 0.5 deep ) 0.11 ( __old_log ) )
        } {}
        = k + k 1
    }
    // the roof: boards from the ridge down, over the porch, too; moss has come on them
    : f z0 - * -0.5 deep 0.45
    : f z1 + * 0.5 deep 1.45
    : i boards 34
    : ~ i side 0
    ~ < side 2 {
        : f s ? == side 0 -1.0 1.0
        : V3 down ( v3_unit ( v3 * s * 0.5 wide - 0.0 1.25 0.0 ) )
        : V3 out ( v3_unit ( v3 * s 1.25 * 0.5 wide 0.0 ) )
        : f long + 0.55 ( float_sqrt + * * 0.5 wide * 0.5 wide * 1.25 1.25 )
        = k 0
        ~ < k boards {
            : f z ( f_lerp z0 z1 / + 0.5 # f k # f boards )
            : f lift ? == % k 2 0 0.0 0.022
            : V3 m ( v3_add ( v3_add ( v3 0.0 + ridge 0.10 z ) ( v3_scale down * 0.5 long ) ) ( v3_scale out lift ) )
            : V3 col ( v3_lerp ( v3_scale ( __old_board ) ( luck l 0.55 0.85 ) ) ( v3 0.070 0.088 0.024 ) ( luck l 0.0 0.75 ) )
            ( __slab o m ( v3_scale down * 0.5 long ) ( v3_scale out 0.014 ) ( v3 0.0 0.0 * 0.66 / - z1 z0 # f boards ) col )
            = k + k 1
        }
        = side + side 1
    }
    ( __log o l ( v3 0.0 + ridge 0.15 z0 ) ( v3 0.0 + ridge 0.15 z1 ) 0.075 ( v3_scale ( __old_log ) 0.8 ) )
    // the porch: posts, a floor that the hut's goes on into, a step
    : f pz + * 0.5 deep 1.25
    ( __log o l ( v3 -1.95 0.0 pz ) ( v3 -1.95 + eaves 0.14 pz ) 0.085 ( __old_log ) )
    ( __log o l ( v3 1.95 0.0 pz ) ( v3 1.95 + eaves 0.14 pz ) 0.085 ( __old_log ) )
    ( __log o l ( v3 -2.3 + eaves 0.16 pz ) ( v3 2.3 + eaves 0.16 pz ) 0.085 ( __old_log ) )
    = k 0
    ~ < k 22 {
        : f x ( f_lerp -2.05 2.05 / + 0.5 # f k 22.0 )
        ( __box o - x 0.088 0.02 * -0.5 deep + x 0.088 0.16 + pz 0.10 ( v3_scale ( __old_board ) ( luck l 0.75 1.1 ) ) )
        = k + k 1
    }
    // the door, open outwards, and its frame
    ( __box o -0.53 0.16 + * 0.5 deep 0.04 -0.45 2.08 + * 0.5 deep 0.15 ( __old_board ) )
    ( __box o 0.45 0.16 + * 0.5 deep 0.04 0.53 2.08 + * 0.5 deep 0.15 ( __old_board ) )
    ( __box o -0.53 2.04 + * 0.5 deep 0.04 0.53 2.14 + * 0.5 deep 0.15 ( __old_board ) )
    : V3 hinge ( v3 -0.47 0.0 + * 0.5 deep 0.14 )
    : V3 leaf ( v3_unit ( v3 -0.62 0.0 0.78 ) )
    = k 0
    ~ < k 5 {
        ( __slab o ( v3_add ( v3_mad hinge leaf * 0.18 + 0.5 # f k ) ( v3 0.0 1.10 0.0 ) ) ( v3_scale leaf 0.086 ) ( v3 0.0 0.90 0.0 ) ( v3 * 0.018 . leaf z 0.0 * -0.018 . leaf x ) ( v3_scale ( v3 0.20 0.115 0.065 ) ( luck l 0.8 1.15 ) ) )
        = k + k 1
    }
    // a window on each side: a frame, and dark glass
    = k 0
    ~ < k 2 {
        : f s ? == k 0 -1.0 1.0
        : f x * s + * 0.5 wide 0.115
        ( __box o ( f_min x + x * s 0.02 ) 1.10 -0.45 ( f_max x + x * s 0.02 ) 1.75 0.45 ( v3 0.35 0.34 0.31 ) )
        ( __box o ( f_min x + x * s 0.03 ) 1.15 -0.40 ( f_max x + x * s 0.03 ) 1.70 -0.02 ( v3 0.035 0.045 0.055 ) )
        ( __box o ( f_min x + x * s 0.03 ) 1.15 0.02 ( f_max x + x * s 0.03 ) 1.70 0.40 ( v3 0.035 0.045 0.055 ) )
        = k + k 1
    }
    // inside: a wide bunk at the back, a stove with its pipe through the roof, a table, a bench
    ( __box o -2.0 0.48 -2.45 2.0 0.56 -0.75 ( __old_board ) )
    ( __box o -2.0 0.16 -0.80 2.0 0.50 -0.75 ( v3_scale ( __old_board ) 0.8 ) )
    ( __box o 1.25 0.16 0.55 1.85 0.95 1.25 ( __charred ) )
    ( __log o l ( v3 1.55 0.95 0.90 ) ( v3 1.55 + ridge 0.55 0.90 ) 0.065 ( v3 0.050 0.045 0.042 ) )
    ( __box o -1.95 0.86 0.15 -1.10 0.91 1.55 ( __old_board ) )
    ( __box o -1.90 0.16 0.20 -1.82 0.86 0.28 ( __old_board ) ) ( __box o -1.90 0.16 1.42 -1.82 0.86 1.50 ( __old_board ) )
    ( __box o -1.0 0.55 0.15 -0.72 0.60 1.55 ( __old_board ) ) ( __box o -0.98 0.16 0.20 -0.74 0.55 0.26 ( __old_board ) ) ( __box o -0.98 0.16 1.44 -0.74 0.55 1.50 ( __old_board ) )
    // wood for the next one who comes, stacked under the eaves
    = k 0
    ~ < k 44 {
        : f x + 2.42 * 0.0 # f k
        ( __log o l ( v3 x + 0.09 * 0.125 # f / k 11 + -2.1 * 0.135 # f % k 11 ) ( v3 + x 0.34 + 0.09 * 0.125 # f / k 11 + -2.1 * 0.135 # f % k 11 ) 0.062 ( v3 0.24 0.19 0.135 ) )
        = k + k 1
    }
    ( __box o -0.75 -0.3 + pz 0.18 0.75 0.05 + pz 0.62 ( v3 0.15 0.15 0.145 ) )
    // it is dim inside
    : ~ i q 0
    ~ < q ( part_vertices o ) {
        : V3 p ( at3 . o pos q )
        : V3 n ( at3 . o nrm q )
        : b within & & < ( float_abs . p x ) 2.19 < ( float_abs . p z ) 2.59 > . p y 0.10
        : b facing | < . n y -0.2 | < * . p x . n x 0.01 < * . p z . n z 0.01
        : f left ? & within < . p y eaves 0.30 ? & < . n y 0.5 > . p y - eaves 0.1 0.30 1.0
        : ~ i c 0
        ~ < c 3 { ( vec_put [f32] . o col + * 4 q c # f32 * left # f ( vec_at [f32] . o col + * 4 q c ) ) = c + c 1 }
        = q + q 1
    }
    ^ ( mesh_of_part `hut` o 0 )
}

// A lean-to: a roof that slopes to the back, walls of logs, a floor to sleep on, and a ring of
// stones in front of it where a fire was.
@ built_lean_to i seed → Mesh {
    : ~ Part o ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9900 )
    : f hx 1.9
    : f back -1.3
    : f front 1.2
    : ~ i k 0
    // the side walls follow the roof; the back is low
    ~ < k 9 {
        : f y + 0.12 * 0.20 # f k
        : f z ( f_lerp back front ( f_clamp / - y 0.55 1.45 0.0 1.0 ) )
        ? < z - front 0.25 { ( __log o l ( v3 - 0.0 hx y z ) ( v3 - 0.0 hx y front ) 0.10 ( __old_log ) ) ( __log o l ( v3 hx y z ) ( v3 hx y front ) 0.10 ( __old_log ) ) } {}
        ? < k 3 { ( __log o l ( v3 - 0.0 + hx 0.2 + y 0.10 back ) ( v3 + hx 0.2 + y 0.10 back ) 0.10 ( __old_log ) ) } {}
        = k + k 1
    }
    ( __log o l ( v3 - 0.0 hx 0.0 front ) ( v3 - 0.0 hx 2.05 front ) 0.085 ( __old_log ) )
    ( __log o l ( v3 hx 0.0 front ) ( v3 hx 2.05 front ) 0.085 ( __old_log ) )
    ( __log o l ( v3 -2.35 2.08 front ) ( v3 2.35 2.08 front ) 0.09 ( __old_log ) )
    : V3 low ( v3 0.0 0.62 - back 0.45 )
    : V3 top ( v3 0.0 2.32 + front 0.55 )
    : V3 along ( v3_sub top low )
    : V3 d ( v3_unit along )
    : V3 up ( v3 0.0 . d z - 0.0 . d y )
    = k 0
    ~ < k 24 {
        : f x ( f_lerp -2.35 2.35 / + 0.5 # f k 24.0 )
        : V3 m ( v3_add ( v3_mad ( v3_lerp low top 0.5 ) up ? == % k 2 0 0.0 0.02 ) ( v3 x 0.0 0.0 ) )
        ( __slab o m ( v3 0.108 0.0 0.0 ) ( v3_scale up 0.014 ) ( v3_scale along 0.5 ) ( v3_lerp ( v3_scale ( __old_board ) ( luck l 0.6 0.9 ) ) ( v3 0.075 0.090 0.028 ) ( luck l 0.0 0.6 ) ) )
        = k + k 1
    }
    = k 0
    ~ < k 18 {
        : f x ( f_lerp -1.8 1.8 / + 0.5 # f k 18.0 )
        ( __box o - x 0.094 0.26 + back 0.1 + x 0.094 0.31 - front 0.1 ( v3_scale ( __old_board ) ( luck l 0.8 1.12 ) ) )
        = k + k 1
    }
    ( __log o l ( v3 -1.9 0.16 front ) ( v3 1.9 0.16 front ) 0.13 ( __old_log ) )
    // the fire: stones, ash, ends of burnt logs; and logs to sit on
    = k 0
    ~ < k 11 {
        : f a * 6.283185307179586 / # f k 11.0
        : f s ( luck l 0.10 0.17 )
        : f x * 0.62 ( float_cos a )
        : f z + 3.4 * 0.62 ( float_sin a )
        ( __slab o ( v3 x * 0.5 s z ) ( v3 * s ( float_cos a ) * 0.2 s * s ( float_sin a ) ) ( v3 * -0.15 s * 0.8 s 0.0 ) ( v3 * -0.8 * s ( float_sin a ) 0.0 * 0.8 * s ( float_cos a ) ) ( v3_scale ( v3 0.16 0.155 0.15 ) ( luck l 0.6 1.15 ) ) )
        = k + k 1
    }
    ( __box o -0.45 -0.1 2.95 0.45 0.045 3.85 ( v3 0.10 0.098 0.095 ) )
    ( __log o l ( v3 -0.34 0.09 3.2 ) ( v3 0.30 0.13 3.62 ) 0.055 ( __charred ) )
    ( __log o l ( v3 0.34 0.09 3.15 ) ( v3 -0.22 0.15 3.66 ) 0.05 ( __charred ) )
    ( __log o l ( v3 -1.95 0.17 2.5 ) ( v3 -1.5 0.17 4.4 ) 0.17 ( __old_log ) )
    ( __log o l ( v3 1.95 0.17 2.5 ) ( v3 1.5 0.17 4.4 ) 0.17 ( __old_log ) )
    ^ ( mesh_of_part `lean-to` o 0 )
}

// Half the boat's width and how high its side is at t (0 the stern, 1 the bow), a share `h` up.
@ __hull f t f h → V3 {
    : f wide * 0.66 * ( float_pow ( f_max 0.0 ( float_sin * 3.14159265 + 0.10 * 0.90 t ) ) 0.62 ) ( f_lerp 1.0 0.96 t )
    : f keel * 0.20 ( float_pow ( float_abs - * 2.0 t 1.0 ) 3.0 )
    : f top + 0.46 * 0.24 ( float_pow ( float_abs - * 2.0 t 0.9 ) 2.4 )
    ^ @ V3 { * wide ( float_pow h 0.55 ) ( f_lerp keel top h ) ( f_lerp -2.25 2.35 t ) }
}

// A rowing boat that has lain on the shore for forty years: on its side, strakes sprung or gone, a
// thwart fallen in, moss where the water stood.
@ built_boat i seed → Mesh {
    : ~ Part o ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9950 )
    : i ends 12
    : i strakes 5
    : ~ i side 0
    ~ < side 2 {
        : f s ? == side 0 -1.0 1.0
        : ~ i j 0
        ~ < j strakes {
            : f h0 / # f j # f strakes
            : f h1 / + 1.08 # f j # f strakes
            // (a strake breaks off somewhere; the upper ones went first)
            : f breaks ? < ( luck l 0.0 1.0 ) * 0.16 # f j ( luck l 0.25 0.85 ) 2.0
            : f gap ( luck l 0.10 0.30 )
            : V3 col ( v3_scale ( v3_lerp ( __old_board ) ( v3 0.16 0.07 0.045 ) ( luck l 0.0 0.35 ) ) ( luck l 0.65 1.05 ) )
            : ~ i k 0
            ~ < k ends {
                : f t0 / # f k # f ends
                : f t1 / + 1.0 # f k # f ends
                ? & > t0 breaks < t0 + breaks gap { = k + k 1 continue } {}
                : V3 a ( __hull t0 h0 )
                : V3 b2 ( __hull t1 h0 )
                : V3 c ( __hull t1 h1 )
                : V3 d ( __hull t0 h1 )
                : f out + 0.0 * 0.012 # f % j 2
                : V3 a1 ( v3 * s + . a x out . a y . a z )
                : V3 b1 ( v3 * s + . b2 x out . b2 y . b2 z )
                : V3 c1 ( v3 * s + . c x out . c y . c z )
                : V3 d1 ( v3 * s + . d x out . d y . d z )
                : V3 wet ( v3_lerp col ( v3 0.055 0.070 0.022 ) ? < j 2 ( luck l 0.1 0.7 ) 0.0 )
                // (both sides of a board, a finger apart)
                : V3 in ( v3 * s -0.022 0.0 0.0 )
                ? > s 0.0 { ( __face o a1 d1 c1 b1 wet ) ( __face o ( v3_add a1 in ) ( v3_add b1 in ) ( v3_add c1 in ) ( v3_add d1 in ) ( v3_scale wet 0.7 ) ) } { ( __face o a1 b1 c1 d1 wet ) ( __face o ( v3_add a1 in ) ( v3_add d1 in ) ( v3_add c1 in ) ( v3_add b1 in ) ( v3_scale wet 0.7 ) ) }
                = k + k 1
            }
            = j + j 1
        }
        = side + side 1
    }
    // ribs, the stem, and what is left of the seats
    : ~ i k 1
    ~ < k 9 {
        : f t / # f k 9.0
        : ~ i j 0
        ~ < j 6 {
            : f s ? < j 3 -1.0 1.0
            : V3 a ( __hull t / # f % j 3 3.0 )
            : V3 b2 ( __hull t / + 1.0 # f % j 3 3.0 )
            ? < ( luck l 0.0 1.0 ) 0.88 {
                : i v ( part_vertices o )
                ( stick o ( v3 * s - . a x 0.03 + . a y 0.01 . a z ) ( v3 * s - . b2 x 0.03 . b2 y . b2 z ) 0.018 0.016 4 )
                ( paint_from o v ( v3_scale ( __old_log ) 0.7 ) )
            } {}
            = j + j 1
        }
        = k + k 1
    }
    : V3 stem ( __hull 1.0 1.0 )
    ( __log o l ( v3 0.0 0.14 2.10 ) ( v3 0.0 + . stem y 0.10 + . stem z 0.05 ) 0.035 ( __old_log ) )
    : V3 mid ( __hull 0.45 0.72 )
    ( __slab o ( v3 0.0 . mid y . mid z ) ( v3 . mid x 0.0 0.0 ) ( v3 0.0 0.014 0.0 ) ( v3 0.0 0.0 0.12 ) ( __old_board ) )
    ( __slab o ( v3 0.10 0.20 -0.95 ) ( v3 0.50 0.16 0.10 ) ( v3 -0.004 0.014 0.0 ) ( v3 -0.02 0.0 0.11 ) ( v3_scale ( __old_board ) 0.8 ) )
    // it lies on one side, the bow a little up, sunk into the shore
    : f roll 0.34
    : f pitch -0.05
    : ~ i q 0
    ~ < q ( part_vertices o ) {
        ( __tip . o pos q roll pitch -0.10 )
        ( __tip . o nrm q roll pitch 0.0 )
        = q + q 1
    }
    ^ ( mesh_of_part `boat` o 0 )
}

@ __tip ( Vec f32 ) v i k f roll f pitch f down → v {
    : V3 p ( at3 v k )
    : f x - * . p x ( float_cos roll ) * . p y ( float_sin roll )
    : f y + * . p x ( float_sin roll ) * . p y ( float_cos roll )
    : f y2 - * y ( float_cos pitch ) * . p z ( float_sin pitch )
    : f z + * y ( float_sin pitch ) * . p z ( float_cos pitch )
    ( vec_put [f32] v * 3 k # f32 x ) ( vec_put [f32] v + * 3 k 1 # f32 + y2 down ) ( vec_put [f32] v + * 3 k 2 # f32 z )
}

// Three metres of boards over wet ground: two planks on cross logs, along z.
@ built_boards i seed → Mesh {
    : ~ Part o ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9990 )
    ( __log o l ( v3 -0.34 0.06 -1.15 ) ( v3 0.34 0.06 -1.15 ) 0.06 ( v3_scale ( __old_log ) 0.8 ) )
    ( __log o l ( v3 -0.34 0.06 1.15 ) ( v3 0.34 0.06 1.15 ) 0.06 ( v3_scale ( __old_log ) 0.8 ) )
    ( __slab o ( v3 -0.13 0.145 0.0 ) ( v3 0.105 0.0 0.008 ) ( v3 0.0 0.024 0.0 ) ( v3 -0.02 0.0 1.53 ) ( v3_scale ( __old_board ) ( luck l 0.8 1.1 ) ) )
    ( __slab o ( v3 0.13 0.15 0.03 ) ( v3 0.10 0.0 -0.006 ) ( v3 0.0 0.024 0.0 ) ( v3 0.015 0.0 1.52 ) ( v3_scale ( __old_board ) ( luck l 0.8 1.1 ) ) )
    ^ ( mesh_of_part `boards` o 0 )
}

// A tent for two, its door open: cloth over two bows, the ground sheet, a mat and a sleeping bag thrown back, a rucksack
// at the foot, and lines to pegs. The cloth is seen from both sides, and is lighter from within, where light comes through.
@ built_tent i seed → Mesh {
    : ~ Part o ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9950 )
    : i across 14
    : i along 10
    : ~ i side 0
    ~ < side 2 {
        : i v ( part_vertices o )
        : f s ? == side 0 1.0 -1.0
        : ~ i j 0
        ~ <= j along {
            : f t / # f j # f along
            : f z ( f_lerp -1.28 1.22 t )
            // (high over the door, low over the feet, and hanging a little between the bows)
            : f high * - 1.0 * 0.05 ( float_sin * 9.42 t ) ( f_lerp 0.52 1.10 ( f_smoothstep -0.10 0.72 t ) )
            : f wide * ( f_lerp 0.60 0.86 ( f_smoothstep -0.10 0.60 t ) ) - 1.0 * 0.03 ( float_sin * 9.42 t )
            : ~ i k 0
            ~ <= k across {
                : f a * 3.141592653589793 / # f k # f across
                : f x ( float_cos a )
                : f y ( float_pow ( f_max 0.0 ( float_sin a ) ) 0.72 )
                : f in ? == side 0 0.0 0.012
                // (the cloth goes down to the ground where that is lower than the floor)
                ( push3 . o pos ( v3 * x - wide in ? | == k 0 == k across -0.14 * y - high in z ) )
                ( push3 . o nrm ( v3_scale ( v3_unit ( v3 * x high * 1.1 * y wide * -0.25 ( f_smoothstep 0.5 0.0 t ) ) ) s ) )
                // a darker hem, a band over each bow, and folds
                : f fold * 0.10 ( fbm3 + seed 3 ( v3 * 2.2 x * 3.0 y * 2.0 z ) 3 2.0 0.5 )
                : b hem < y 0.16
                : V3 c ? hem ( v3 0.055 0.060 0.058 ) ( v3 0.46 0.135 0.028 )
                ( push3 . o col ( v3_scale c + ? == side 0 1.0 1.35 fold ) )
                ( vec_push [f32] . o col # f32 1.0 )
                ? & < j along < k across {
                    : i q + v + * j + across 1 k
                    ? == side 0 { ( part_quad o q + + q across 1 + + q across 2 + q 1 ) } { ( part_quad o q + q 1 + + q across 2 + + q across 1 ) }
                } {}
                = k + k 1
            }
            = j + j 1
        }
        = side + side 1
    }
    // closed behind
    : i v ( part_vertices o )
    ( push3 . o pos ( v3 0.0 0.0 -1.30 ) ) ( push3 . o nrm ( v3 0.0 0.0 -1.0 ) )
    : ~ i k 0
    ~ <= k across {
        : f a * 3.141592653589793 / # f k # f across
        ( push3 . o pos ( v3 * 0.60 ( float_cos a ) * 0.525 ( float_pow ( f_max 0.0 ( float_sin a ) ) 0.72 ) -1.28 ) )
        ( push3 . o nrm ( v3 0.0 0.0 -1.0 ) )
        ? > k 0 { ( part_tri o v + v k + + v k 1 ) ( part_tri o v + + v k 1 + v k ) } {}
        = k + k 1
    }
    ( paint_from o v ( v3 0.42 0.125 0.027 ) )
    // the bow over the door, and the door's cloth rolled up beside it
    = k 0
    ~ < k across {
        : f a * 3.141592653589793 / # f k # f across
        : f b2 * 3.141592653589793 / # f + k 1 # f across
        : i m ( part_vertices o )
        ( stick o ( v3 * 0.865 ( float_cos a ) * 1.105 ( float_pow ( f_max 0.0 ( float_sin a ) ) 0.72 ) 1.22 ) ( v3 * 0.865 ( float_cos b2 ) * 1.105 ( float_pow ( f_max 0.0 ( float_sin b2 ) ) 0.72 ) 1.22 ) 0.008 0.008 5 )
        ( paint_from o m ( v3 0.10 0.10 0.11 ) )
        = k + k 1
    }
    : i roll ( part_vertices o )
    ( stick o ( v3 0.80 0.04 1.20 ) ( v3 0.60 0.86 1.20 ) 0.045 0.035 7 )
    ( paint_from o roll ( v3 0.34 0.10 0.022 ) )
    // what one lay on and in
    ( __box o -0.80 0.0 -1.24 0.80 0.012 1.20 ( v3 0.040 0.046 0.044 ) )
    ( __box o -0.62 0.012 -1.10 -0.06 0.045 0.80 ( v3 0.050 0.095 0.060 ) )
    : Part bag ( shape_field ( v3 -0.70 -0.02 -1.15 ) ( v3 0.02 0.34 0.85 ) 0.045 \ V3 p → f {
        : f x / + . p x 0.34 0.27
        : f z / + . p z 0.15 0.88
        : f y / - . p y 0.075 + 0.075 * 0.02 ( float_sin * 21.0 . p z )
        ^ * 0.07 - ( float_pow + + * * x x * x x * * z z * z z * y y 0.5 ) 1.0
    } )
    : i b0 ( part_vertices o )
    ( part_join o bag ( aff_one ) )
    ( __fill_from o b0 ( v3 0.034 0.050 0.078 ) )
    : Part pack ( shape_field ( v3 0.10 -0.02 -1.15 ) ( v3 0.62 0.62 -0.45 ) 0.045 \ V3 p → f {
        : f x / - . p x 0.36 0.17
        : f y / - . p y 0.24 0.25
        : f z / + . p z 0.80 0.14
        ^ * 0.12 - ( float_pow + + * * x x * x x * * y y * y y * * z z * z z 0.25 ) 1.0
    } )
    : i p0 ( part_vertices o )
    ( part_join o pack ( aff_one ) )
    ( __fill_from o p0 ( v3 0.075 0.085 0.045 ) )
    // the lines
    = k 0
    ~ < k 4 {
        : f x ? == % k 2 0 1.0 -1.0
        : V3 from ? < k 2 ( v3 * 0.70 x 0.62 1.22 ) ( v3 * 0.46 x 0.34 -1.26 )
        : V3 to ? < k 2 ( v3 * 1.45 x 0.0 1.85 ) ( v3 * 1.10 x 0.0 -1.95 )
        : i m ( part_vertices o )
        ( stick o from to 0.0022 0.0022 3 )
        ( paint_from o m ( v3 0.55 0.55 0.42 ) )
        : i peg ( part_vertices o )
        ( stick o ( v3_add to ( v3 0.0 -0.05 0.0 ) ) ( v3_add to ( v3 * 0.02 x 0.06 0.0 ) ) 0.005 0.005 4 )
        ( paint_from o peg ( v3 0.35 0.36 0.37 ) )
        = k + k 1
    }
    ^ ( mesh_of_part `tent` o 0 )
}

// Logs by the side of the road, stacked on two bearers, for a lorry to fetch: five metres long, their ends pale.
@ built_log_pile i seed → Mesh {
    : ~ Part o ( part_new 0 )
    : ~ Luck l ( luck_new + seed 9970 )
    ( __log o l ( v3 -1.6 0.07 -1.5 ) ( v3 -1.6 0.07 1.5 ) 0.08 ( __old_log ) )
    ( __log o l ( v3 1.6 0.07 -1.5 ) ( v3 1.6 0.07 1.5 ) 0.08 ( __old_log ) )
    : ~ i row 0
    ~ < row 6 {
        : i many - 11 row
        : ~ i k 0
        ~ < k many {
            : f r ( luck l 0.095 0.135 )
            : f z * 0.262 - # f k * 0.5 # f - many 1
            : f y + 0.27 * 0.222 # f row
            : f off ( luck l -0.14 0.14 )
            ( __log o l ( v3 - off 2.5 + y ( luck l -0.01 0.01 ) z ) ( v3 + off 2.5 + y ( luck l -0.01 0.01 ) + z ( luck l -0.02 0.02 ) ) r ? < ( luck l 0.0 1.0 ) 0.6 ( v3 0.125 0.062 0.032 ) ( v3 0.082 0.060 0.046 ) )
            = k + k 1
        }
        = row + row 1
    }
    ^ ( mesh_of_part `log pile` o 0 )
}

// One colour for all that came after vertex `v` and brought none.
@ __fill_from inout Part o i v V3 col → v {
    ~ < ( vec_len [f32] . o col ) * 4 ( part_vertices o ) { ( vec_push [f32] . o col # f32 1.0 ) }
    : ~ i k v
    ~ < k ( part_vertices o ) {
        : f shade + 0.86 * 0.14 . ( at3 . o nrm k ) y
        ( vec_put [f32] . o col * 4 k # f32 * shade . col x )
        ( vec_put [f32] . o col + * 4 k 1 # f32 * shade . col y )
        ( vec_put [f32] . o col + * 4 k 2 # f32 * shade . col z )
        = k + k 1
    }
}
