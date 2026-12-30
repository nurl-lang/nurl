// worldgen/sprig.nu — the small things plants are made of: needles, leaves, blades,
// sticks, and the chance that makes each a little different.

$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene3d.nu`

// A row of random numbers.
: Luck { i seed i k }

@ luck_new i seed → Luck { ^ @ Luck { seed 0 } }

@ luck inout Luck l f lo f hi → f {
    = . l k + . l k 1
    ^ ( rand_between . l seed . l k lo hi )
}

@ luck_i inout Luck l i n → i { ^ # i ( luck l 0.0 - # f n 0.000001 ) }

// A triangle that knows only itself, its normal its own.
@ _tri3 inout Part p V3 a V3 b V3 c → v {
    : V3 n ( v3_unit ( v3_cross ( v3_sub b a ) ( v3_sub c a ) ) )
    : i v ( part_vertices p )
    ( push3 . p pos a ) ( push3 . p pos b ) ( push3 . p pos c )
    ( push3 . p nrm n ) ( push3 . p nrm n ) ( push3 . p nrm n )
    ( part_tri p v + v 1 + v 2 )
}

@ needle inout Part p V3 at V3 dir V3 side f len f wid → v {
    ( _tri3 p ( v3_mad at side * -0.5 wid ) ( v3_mad at side * 0.5 wid ) ( v3_mad at dir len ) )
}

// A blade from a to b, broadest `where` of the way, bent along its middle by `fold`
// (metres its edges stand above it along `up`).
@ blade inout Part p V3 a V3 b V3 side V3 up f wid f where f fold → v {
    : V3 m ( v3_mad ( v3_lerp a b where ) up fold )
    : V3 l ( v3_mad m side * -0.5 wid )
    : V3 r ( v3_mad m side * 0.5 wid )
    : V3 n0 ( v3_unit ( v3_cross ( v3_sub r a ) ( v3_sub b a ) ) )
    : V3 n1 ( v3_unit ( v3_cross ( v3_sub b a ) ( v3_sub l a ) ) )
    : V3 mid ( v3_unit ( v3_add n0 n1 ) )
    : i v ( part_vertices p )
    ( push3 . p pos a ) ( push3 . p pos r ) ( push3 . p pos b ) ( push3 . p pos l )
    ( push3 . p nrm mid ) ( push3 . p nrm n0 ) ( push3 . p nrm mid ) ( push3 . p nrm n1 )
    ( part_tri p v + v 1 + v 2 ) ( part_tri p v + v 2 + v 3 )
}

// A stick of `sides` sides, open at its ends.
@ stick inout Part p V3 a V3 b f ra f rb i sides → v {
    : V3 d ( v3_unit ( v3_sub b a ) )
    : V3 x ( v3_basis_x d )
    : V3 y ( v3_cross d x )
    : i v ( part_vertices p )
    : ~ i k 0
    ~ < k sides {
        : f an * 6.283185307179586 / # f k # f sides
        : V3 o ( v3_add ( v3_scale x ( float_cos an ) ) ( v3_scale y ( float_sin an ) ) )
        ( push3 . p pos ( v3_mad a o ra ) ) ( push3 . p pos ( v3_mad b o rb ) )
        ( push3 . p nrm o ) ( push3 . p nrm o )
        : i q + v * 2 k
        : i e + v * 2 % + k 1 sides
        ( part_quad p q e + e 1 + q 1 )
        = k + k 1
    }
}

// Something with a frame: where it is, along what, and the two directions across.
: Arm { V3 at V3 along V3 side V3 up }

@ arm_of V3 at V3 along V3 up → Arm {
    : V3 d ( v3_unit along )
    : V3 s ( v3_unit_or ( v3_cross d up ) ( v3_basis_x d ) )
    ^ @ Arm { at d s ( v3_cross s d ) }
}

// The direction `out` degrees off the arm, `round` degrees about it (0: to its side,
// 90: up).
@ arm_dir Arm a f out f round → V3 {
    : f o * 0.017453292519943295 out
    : f r * 0.017453292519943295 round
    : V3 across ( v3_add ( v3_scale . a side ( float_cos r ) ) ( v3_scale . a up ( float_sin r ) ) )
    ^ ( v3_add ( v3_scale . a along ( float_cos o ) ) ( v3_scale across ( float_sin o ) ) )
}

// A leaf's or a needle's material: thin, light comes through.
@ leaf_material s name V3 c f through V3 tint f rough → Material {
    : ~ Material m ( material_new name c 0.0 rough )
    = . m two_sided T
    = . m through through
    = . m through_tint tint
    ^ m
}

// A colour for every vertex put in since the part had `from` of them.
@ paint_from inout Part p i from V3 c → v {
    : ~ i k from
    ~ < k ( part_vertices p ) { ( push3 . p col c ) ( vec_push [f32] . p col # f32 1.0 ) = k + k 1 }
}
