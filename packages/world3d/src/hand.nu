// world3d/hand.nu — a left hand that holds something flat, palm up, and the sleeve it comes out of.
//
// It is made the way a sculptor lays it out: bones with flesh round them, grown together where a hand is
// one piece and apart where fingers lie side by side. Lengths are millimetres here; x is to the right, y up and
// z towards who holds it. What is held lies flat on it with its middle at 0.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`

// From one joint to the next, and how thick the flesh is at both.
: _Bone { V3 a V3 b f ra f rb }

// The bones of each finger, the thumb first, and those of the palm; and a frame: where the wrist is, which way the
// fingers go, the side of the thumb, and out of the palm.
: _Hand { ( Vec ( Vec _Bone ) ) fingers ( Vec _Bone ) palm V3 wrist V3 along V3 side V3 out }

// How far from a bone's flesh: below zero inside.
@ __to_bone V3 p _Bone o → f {
    : V3 d ( v3_sub . o b . o a )
    : f t ( f_clamp / ( v3_dot ( v3_sub p . o a ) d ) ( v3_dot d d ) 0.0 1.0 )
    ^ - ( v3_dist p ( v3_mad . o a d t ) ) + . o ra * t - . o rb . o ra
}

// The nearer of two, grown together over a width of `k`.
@ __grown f a f b f k → f {
    : f h ( f_max 0.0 - k ( float_abs - a b ) )
    ^ - ( f_min a b ) / * h h * 4.0 k
}

@ __place _Hand h f a f s f o → V3 { ^ ( v3_mad ( v3_mad ( v3_mad . h wrist . h along a ) . h side s ) . h out o ) }

// A finger of three bones from a knuckle, that turns aside by `aside` and bends at its joints by `bends`, in radians;
// `longs`: how long the bones are; r0 … r3: how thick it is at its root, its joints and its tip.
@ __finger _Hand h V3 knuckle f aside V3 bends V3 longs f r0 f r1 f r2 f r3 → ( Vec _Bone ) {
    : ~ ( Vec _Bone ) all ( vec_new [_Bone] )
    : V3 ahead ( v3_unit ( v3_mad . h along . h side aside ) )
    : ~ V3 from knuckle
    : ~ f turn 0.0
    : ~ i k 0
    ~ < k 3 {
        = turn + turn ?? k { 0 → . bends x 1 → . bends y _ → . bends z }
        : f long ?? k { 0 → . longs x 1 → . longs y _ → . longs z }
        : V3 to ( v3_mad ( v3_mad from ahead * ( float_cos turn ) long ) . h out * ( float_sin turn ) long )
        ( vec_push [_Bone] all @ _Bone { from to ?? k { 0 → r0 1 → r1 _ → r2 } ?? k { 0 → r1 1 → r2 _ → r3 } } )
        = from to
        = k + k 1
    }
    ^ all
}

// The hand as it holds a compass: the palm and the first joints under it, the fingers up past its far right corner, the
// thumb along its left edge.
@ __holding → _Hand {
    : V3 along ( v3_unit ( v3 0.50 0.06 -0.86 ) )
    : V3 side ( v3_unit ( v3_cross ( v3 0.0 1.0 0.0 ) along ) )
    : V3 out ( v3_unit ( v3_cross along side ) )
    : ~ _Hand h @ _Hand { ( vec_new [( Vec _Bone )] ) ( vec_new [_Bone] ) ( v3 -46.0 -33.0 78.0 ) along side out }
    : ~ ( Vec _Bone ) thumb ( vec_new [_Bone] )
    : V3 t0 ( __place h 20.0 24.0 2.0 )
    : V3 t1 ( __place h 52.0 46.0 11.0 )
    : V3 t2 ( v3 -40.5 2.5 -12.0 )
    : V3 t3 ( v3 -26.5 10.2 -34.0 )
    ( vec_push [_Bone] thumb @ _Bone { t0 t1 16.0 12.5 } )
    ( vec_push [_Bone] thumb @ _Bone { t1 t2 12.0 10.3 } )
    ( vec_push [_Bone] thumb @ _Bone { t2 t3 10.6 8.2 } )
    ( vec_push [( Vec _Bone )] . h fingers thumb )
    ( vec_push [( Vec _Bone )] . h fingers ( __finger h ( __place h 95.0 27.0 1.0 ) 0.10 ( v3 0.10 0.55 0.45 ) ( v3 43.0 25.0 19.0 ) 11.2 9.8 8.6 7.4 ) )
    ( vec_push [( Vec _Bone )] . h fingers ( __finger h ( __place h 98.0 7.0 0.0 ) 0.02 ( v3 0.12 0.62 0.45 ) ( v3 47.0 28.0 20.0 ) 11.2 9.9 8.7 7.5 ) )
    ( vec_push [( Vec _Bone )] . h fingers ( __finger h ( __place h 92.0 -13.0 0.0 ) -0.06 ( v3 0.20 0.72 0.45 ) ( v3 43.0 27.0 20.0 ) 10.6 9.3 8.2 7.1 ) )
    ( vec_push [( Vec _Bone )] . h fingers ( __finger h ( __place h 83.0 -31.0 1.0 ) -0.16 ( v3 0.32 0.78 0.42 ) ( v3 34.0 20.0 18.0 ) 9.4 8.1 7.2 6.2 ) )
    // the palm: from the wrist to each knuckle, the ball of the thumb and that of the little finger
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 4.0 13.0 0.0 ) ( __place h 93.0 27.0 -1.0 ) 14.5 11.5 } )
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 2.0 4.0 0.0 ) ( __place h 96.0 7.0 -2.0 ) 15.0 11.5 } )
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 2.0 -5.0 0.0 ) ( __place h 90.0 -13.0 -2.0 ) 15.0 11.0 } )
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 4.0 -13.0 0.0 ) ( __place h 81.0 -31.0 -1.0 ) 14.0 10.0 } )
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 22.0 20.0 6.0 ) ( __place h 50.0 33.0 6.0 ) 17.0 13.0 } )
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 16.0 -21.0 4.0 ) ( __place h 58.0 -29.0 3.0 ) 13.0 11.0 } )
    // and the arm, flatter than it is wide
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 4.0 9.0 0.0 ) ( __place h -120.0 12.0 -14.0 ) 17.5 24.0 } )
    ( vec_push [_Bone] . h palm @ _Bone { ( __place h 4.0 -9.0 0.0 ) ( __place h -120.0 -12.0 -14.0 ) 17.5 24.0 } )
    ^ h
}

@ __flesh _Hand h V3 p → f {
    : ~ f palm 1000.0
    ~ o . h palm { = palm ( __grown palm ( __to_bone p o ) 13.0 ) }
    : ~ f all palm
    ~ one . h fingers {
        : ~ f d 1000.0
        ~ o one { = d ( __grown d ( __to_bone p o ) 3.0 ) }
        // (each grows out of the palm; side by side they only touch)
        = all ( f_min all ( __grown palm d 11.0 ) )
    }
    ^ all
}

// The nail of the thumb, which lies upwards.
@ __nail _Hand h V3 p → f {
    : _Bone o ( vec_at [_Bone] ( vec_at [( Vec _Bone )] . h fingers 0 ) 2 )
    : V3 d ( v3_unit ( v3_sub . o b . o a ) )
    : V3 up ( v3_unit ( v3_sub ( v3 -0.25 1.0 0.1 ) ( v3_scale d ( v3_dot ( v3 -0.25 1.0 0.1 ) d ) ) ) )
    : V3 q ( v3_sub p ( v3_mad ( v3_mad . o b d -1.5 ) up 5.6 ) )
    : V3 e @ V3 { / ( v3_dot q d ) 8.6 / ( v3_dot q ( v3_cross d up ) ) 6.6 / ( v3_dot q up ) 3.2 }
    ^ * 3.2 - ( v3_len e ) 1.0
}

// The sleeve: a tube in folds, open where the hand comes out.
@ __sleeve _Hand h V3 p → f {
    : V3 q ( v3_sub p . h wrist )
    : f back - 0.0 ( v3_dot q . h along )
    : f round ( float_atan2 ( v3_dot q . h out ) ( v3_dot q . h side ) )
    : f folds + * 1.6 ( float_sin + * 0.16 back * 1.0 ( float_sin + round * 0.05 back ) ) * 1.3 ( float_sin + * 3.0 round * 0.07 back )
    : f hem * 2.2 ( f_smoothstep 46.0 42.0 back )
    : f tube - ( __to_bone p @ _Bone { ( __place h -30.0 0.0 -2.0 ) ( __place h -260.0 0.0 -30.0 ) 37.0 52.0 } ) + folds hem
    : f mouth ( __to_bone p @ _Bone { ( __place h 20.0 0.0 0.0 ) ( __place h -58.0 0.0 -5.0 ) 33.0 33.5 } )
    // (cut off square in front)
    ^ ( f_max ( f_max tube - 0.0 mouth ) - 30.0 back )
}

@ __skin_at V3 p f deep → V3 {
    : f spots ( fbm3 7 ( v3_scale p 0.09 ) 3 2.1 0.5 )
    : V3 c ( v3_lerp ( v3 0.50 0.285 0.205 ) ( v3 0.58 0.30 0.225 ) ( f_clamp + 0.5 * 0.9 spots 0.0 1.0 ) )
    ^ ( v3_lerp c ( v3 0.40 0.165 0.115 ) ( f_clamp deep 0.0 1.0 ) )
}

// The hand with its sleeve, in metres. A corner's colour is its own; its first place in the texture says what it is, 0 skin,
// 1 cloth, 2 nail, and its second how much of the light round it reaches it.
@ holding_hand f cell → Part {
    : _Hand h ( __holding )
    : ( @ f V3 ) all \ V3 p → f { ^ ( f_min ( __grown ( __flesh h p ) ( __nail h p ) 0.8 ) ( __sleeve h p ) ) }
    // (the sleeve has nothing small, and the arm in it ends unseen)
    : ~ Part p ( shape_field ( v3 -100.0 -78.0 -112.0 ) ( v3 76.0 46.0 128.0 ) cell \ V3 p → f { ^ ( __grown ( __flesh h p ) ( __nail h p ) 0.8 ) } )
    ( part_join p ( shape_field ( v3 -215.0 -125.0 80.0 ) ( v3 20.0 30.0 250.0 ) * 2.2 cell \ V3 p → f { ^ ( __sleeve h p ) } ) ( aff_one ) )
    : [f fars [f | 3.0 7.0 14.0 26.0]
    : ~ i k 0
    ~ < k ( part_vertices p ) {
        : V3 q ( at3 . p pos k )
        : V3 n ( at3 . p nrm k )
        : f skin ( __flesh h q )
        : f nail ( __nail h q )
        : f cloth ( __sleeve h q )
        // (what is open to the sky: how much nearer the flesh is, some way out, than it would be on a plain)
        : ~ f open 1.0
        ~ far fars { = open - open * 0.27 ( f_clamp - 1.0 / ( all ( v3_mad q n far ) ) far 0.0 1.0 ) }
        : ~ f red 0.0
        ~ one . h fingers {
            : _Bone tip ( vec_at [_Bone] one 2 )
            = red ( f_max red * 0.34 ( f_smoothstep 20.0 7.0 ( v3_dist q . tip b ) ) )
            // (the lines at the joints, on the inside)
            : ~ i j 1
            ~ < j 3 {
                : _Bone o ( vec_at [_Bone] one j )
                : V3 d ( v3_unit ( v3_sub . o b . o a ) )
                : f on ( v3_dot ( v3_sub q . o a ) d )
                ? < ( v3_dist q . o a ) + . o ra 4.0 { = red ( f_max red * 0.55 ( f_smoothstep 1.9 0.3 ( float_abs on ) ) ) } {}
                = j + j 1
            }
        }
        : b is_cloth < cloth ( f_min skin nail )
        : b is_nail & ! is_cloth < nail - skin 0.15
        : V3 c ? is_cloth ( v3_lerp ( v3 0.050 0.070 0.058 ) ( v3 0.066 0.090 0.074 ) ( f_clamp + 0.5 ( fbm3 3 ( v3_scale q 0.05 ) 3 2.0 0.5 ) 0.0 1.0 ) ) ? is_nail ( v3 0.62 0.38 0.31 ) ( __skin_at q + red * 0.5 - 1.0 open )
        ( push3 . p col c )
        ( vec_push [f32] . p col # f32 1.0 )
        ( vec_set [f32] . p uv * 2 k # f32 ? is_cloth 1.0 ? is_nail 2.0 0.0 )
        ( vec_set [f32] . p uv + * 2 k 1 # f32 ( f_clamp open 0.15 1.0 ) )
        ( put3 . p pos k ( v3_scale q 0.001 ) )
        = k + k 1
    }
    ^ p
}
