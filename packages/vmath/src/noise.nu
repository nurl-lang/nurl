// vmath/noise.nu — seeded noise: the same numbers on every machine.
//
//   ( rand_u01 seed k )            → f   0 ≤ x < 1, number k of the sequence `seed`
//   ( noise3 seed p )              → f   gradient noise, about -1 … 1
//   ( noise2 seed x y )            → f   the same in the plane
//   ( fbm3 seed p oct lac gain )   → f   octaves of it added, about -1 … 1
//   ( ridge3 seed p oct lac gain ) → f   sharp crests, 0 … 1 (mountains)
//   ( cell3 seed p )               → Worley nearest and second nearest feature point
//   ( curl3 seed p )               → V3  a flow without sources (smoke, wind)
//
// Only + - * / floor and square roots go into them, whose results are the same
// in every implementation of IEEE 754.

$ `stdlib/std/float.nu`
$ `vec.nu`

// Mixes the bits of x so that neighbours have nothing in common
// (splitmix64's finaliser).
inline @ hash_mix i x → i {
    : u64 a * ^^ # u64 x >> # u64 x 30 # u64 0xBF58476D1CE4E5B9
    : u64 b * ^^ a >> a 27 # u64 0x94D049BB133111EB
    ^ # i ^^ b >> b 31
}

inline @ hash3 i seed i x i y i z → i {
    ^ ( hash_mix + + + * x 0x1f1f1f1f1f1f1f1b * y 0x2545F4914F6CDD1D * z 0x5851F42D4C957F2D * seed 0x369DEA0F31A53F85 )
}

inline @ hash_u01 i h → f { ^ * # f # i >> # u64 h 11 1.1102230246251565e-16 }

@ rand_u01 i seed i k → f { ^ ( hash_u01 ( hash3 seed k 0 0 ) ) }

@ rand_between i seed i k f lo f hi → f { ^ + lo * ( rand_u01 seed k ) - hi lo }

// One of the twelve edge directions of a cube, times the offset.
inline @ __grad i h f x f y f z → f {
    : i k & h 15
    : f a ? < k 8 x y
    : f b ? < k 4 y ? | == k 12 == k 14 x z
    ^ + ? == & k 1 0 a - 0.0 a ? == & k 2 0 b - 0.0 b
}

inline @ __fade f t → f { ^ * * * t t t + * t - * t 6.0 15.0 10.0 }

@ noise3 i seed V3 p → f {
    : f fx ( float_floor . p x )
    : f fy ( float_floor . p y )
    : f fz ( float_floor . p z )
    // past what an integer holds there is no lattice cell to speak of
    ? & & < ( float_abs fx ) 1.0e15 < ( float_abs fy ) 1.0e15 < ( float_abs fz ) 1.0e15 {} { ^ 0.0 }
    : i ix # i fx
    : i iy # i fy
    : i iz # i fz
    : f x - . p x fx
    : f y - . p y fy
    : f z - . p z fz
    : f u ( __fade x )
    : f v ( __fade y )
    : f w ( __fade z )
    : f x1 - x 1.0
    : f y1 - y 1.0
    : f z1 - z 1.0
    : f a ( f_lerp ( __grad ( hash3 seed ix iy iz ) x y z ) ( __grad ( hash3 seed + ix 1 iy iz ) x1 y z ) u )
    : f b ( f_lerp ( __grad ( hash3 seed ix + iy 1 iz ) x y1 z ) ( __grad ( hash3 seed + ix 1 + iy 1 iz ) x1 y1 z ) u )
    : f c ( f_lerp ( __grad ( hash3 seed ix iy + iz 1 ) x y z1 ) ( __grad ( hash3 seed + ix 1 iy + iz 1 ) x1 y z1 ) u )
    : f d ( f_lerp ( __grad ( hash3 seed ix + iy 1 + iz 1 ) x y1 z1 ) ( __grad ( hash3 seed + ix 1 + iy 1 + iz 1 ) x1 y1 z1 ) u )
    ^ ( f_lerp ( f_lerp a b v ) ( f_lerp c d v ) w )
}

@ noise2 i seed f x f y → f { ^ ( noise3 seed @ V3 { x y 0.5 } ) }

@ fbm3 i seed V3 p i octaves f lacunarity f gain → f {
    : ~ f sum 0.0
    : ~ f amp 1.0
    : ~ f all 0.0
    : ~ V3 q p
    : ~ i k 0
    ~ < k octaves {
        = sum + sum * amp ( noise3 + seed k q )
        = all + all amp
        = amp * amp gain
        = q ( v3_scale q lacunarity )
        = k + k 1
    }
    ^ ? > all 0.0 / sum all 0.0
}

@ ridge3 i seed V3 p i octaves f lacunarity f gain → f {
    : ~ f sum 0.0
    : ~ f amp 1.0
    : ~ f all 0.0
    : ~ f prev 1.0
    : ~ V3 q p
    : ~ i k 0
    ~ < k octaves {
        : f n - 1.0 ( float_abs ( noise3 + seed k q ) )
        : f r * * n n prev
        = sum + sum * amp r
        = all + all amp
        = prev r
        = amp * amp gain
        = q ( v3_scale q lacunarity )
        = k + k 1
    }
    ^ ? > all 0.0 / sum all 0.0
}

: Worley { f d1 f d2 i id }

// Distances to the nearest and the second nearest of one random point in each
// unit cell, and which cell the nearest is in.
@ cell3 i seed V3 p → Worley {
    : f fx ( float_floor . p x )
    : f fy ( float_floor . p y )
    : f fz ( float_floor . p z )
    ? & & < ( float_abs fx ) 1.0e15 < ( float_abs fy ) 1.0e15 < ( float_abs fz ) 1.0e15 {} { ^ @ Worley { 0.0 0.0 0 } }
    : ~ f d1 1.0e30
    : ~ f d2 1.0e30
    : ~ i id 0
    : ~ i dz -1
    ~ <= dz 1 {
        : ~ i dy -1
        ~ <= dy 1 {
            : ~ i dx -1
            ~ <= dx 1 {
                : i h ( hash3 seed + # i fx dx + # i fy dy + # i fz dz )
                : f qx - + + fx # f dx ( hash_u01 h ) . p x
                : f qy - + + fy # f dy ( hash_u01 ( hash_mix h ) ) . p y
                : f qz - + + fz # f dz ( hash_u01 ( hash_mix + h 1 ) ) . p z
                : f d + + * qx qx * qy qy * qz qz
                ? < d d1 { = d2 d1 = d1 d = id h } { ? < d d2 { = d2 d } {} }
                = dx + dx 1
            }
            = dy + dy 1
        }
        = dz + dz 1
    }
    ^ @ Worley { ( float_sqrt d1 ) ( float_sqrt d2 ) id }
}

@ curl3 i seed V3 p → V3 {
    : f e 0.01
    : f k / 0.5 e
    : V3 ex @ V3 { e 0.0 0.0 }
    : V3 ey @ V3 { 0.0 e 0.0 }
    : V3 ez @ V3 { 0.0 0.0 e }
    : i s2 + seed 101
    : i s3 + seed 202
    : f zy - ( noise3 s3 ( v3_add p ey ) ) ( noise3 s3 ( v3_sub p ey ) )
    : f yz - ( noise3 s2 ( v3_add p ez ) ) ( noise3 s2 ( v3_sub p ez ) )
    : f xz - ( noise3 seed ( v3_add p ez ) ) ( noise3 seed ( v3_sub p ez ) )
    : f zx - ( noise3 s3 ( v3_add p ex ) ) ( noise3 s3 ( v3_sub p ex ) )
    : f yx - ( noise3 s2 ( v3_add p ex ) ) ( noise3 s2 ( v3_sub p ex ) )
    : f xy - ( noise3 seed ( v3_add p ey ) ) ( noise3 seed ( v3_sub p ey ) )
    ^ ( v3_scale @ V3 { - zy yz - xz zx - yx xy } k )
}
