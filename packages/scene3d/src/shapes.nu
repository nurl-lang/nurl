// scene3d/shapes.nu — parts made from numbers: closed shapes have their front
// outside, every vertex a normal and a place in the texture.

$ `stdlib/core/vec.nu`
$ `scene.nu`
$ `tools.nu`

// A grid of (nu + 1) × (nv + 1) vertices, f u v → where, for u and v in 0 … 1.
// Its front is where u × v points. Normals come from the surface itself.
@ shape_grid i nu i nv ( @ V3 f f ) at → Part {
    : ~ Part p ( part_new -1 )
    : i cu ? < nu 1 1 nu
    : i cv ? < nv 1 1 nv
    : ~ i j 0
    ~ <= j cv {
        : ~ i k 0
        ~ <= k cu {
            : f u / # f k # f cu
            : f v / # f j # f cv
            ( push3 . p pos ( at u v ) )
            ( push2 . p uv u - 1.0 v )
            = k + k 1
        }
        = j + j 1
    }
    = j 0
    ~ < j cv {
        : ~ i k 0
        ~ < k cu {
            : i a + * j + cu 1 k
            ( part_quad p a + a 1 + + a cu 2 + + a cu 1 )
            = k + k 1
        }
        = j + j 1
    }
    ( part_make_normals p )
    ^ p
}

// w × d, facing up, its middle at the origin.
@ shape_plane f w f d i n → Part {
    ^ ( shape_grid n n \ f u f v → V3 { ^ @ V3 { * w - u 0.5 0.0 * d - 0.5 v } } )
}

@ shape_sphere f r i n → Part {
    : ~ Part p ( part_new -1 )
    : i cu ? < n 3 3 n
    : i cv ? < / cu 2 2 2 / cu 2
    : ~ i j 0
    ~ <= j cv {
        : f v / # f j # f cv
        : f y - 0.0 ( float_cos * v PI )
        : f s ? | == j 0 == j cv 0.0 ( float_sin * v PI )
        : ~ i k 0
        ~ <= k cu {
            : f u / # f k # f cu
            : f a ? == k cu 0.0 * u 6.283185307179586
            : V3 d @ V3 { * s ( float_cos a ) y - 0.0 * s ( float_sin a ) }
            : i _v ( part_vertex p ( v3_scale d r ) d u - 1.0 v )
            = k + k 1
        }
        = j + j 1
    }
    = j 0
    ~ < j cv {
        : ~ i k 0
        ~ < k cu {
            : i a + * j + cu 1 k
            : i b + + a cu 1
            ? > j 0 { ( part_tri p a + a 1 + b 1 ) } {}
            ? < j - cv 1 { ( part_tri p a + b 1 b ) } {}
            = k + k 1
        }
        = j + j 1
    }
    ^ p
}

@ shape_box V3 size → Part {
    : ~ Part p ( part_new -1 )
    : ~ i k 0
    ~ < k 6 {
        : f s ? == & k 1 0 1.0 -1.0
        : i ax / k 2
        : V3 n ? == ax 0 ( v3 s 0.0 0.0 ) ? == ax 1 ( v3 0.0 s 0.0 ) ( v3 0.0 0.0 s )
        : V3 u ? == ax 0 ( v3 0.0 0.0 - 0.0 s ) ? == ax 1 ( v3 1.0 0.0 0.0 ) ( v3 s 0.0 0.0 )
        : V3 v ( v3_cross n u )
        : ~ i c 0
        ~ < c 4 {
            : f a ? | == c 0 == c 3 -1.0 1.0
            : f b ? < c 2 -1.0 1.0
            : V3 q ( v3_add n ( v3_add ( v3_scale u a ) ( v3_scale v b ) ) )
            : i _v ( part_vertex p ( v3_mul q ( v3_scale size 0.5 ) ) n * 0.5 + a 1.0 * 0.5 - 1.0 b )
            = c + c 1
        }
        ( part_quad p * 4 k + * 4 k 1 + * 4 k 2 + * 4 k 3 )
        = k + k 1
    }
    ^ p
}

// A circle at each end where it has a radius: r0 at y = 0, r1 at y = h.
@ shape_cone f r0 f r1 f h i n → Part {
    : ~ Part p ( part_new -1 )
    : i cu ? < n 3 3 n
    : V3 slope ( v3_unit_or @ V3 { h - r0 r1 0.0 } @ V3 { 0.0 1.0 0.0 } )
    : ~ i k 0
    ~ <= k cu {
        : f u / # f k # f cu
        : f a ? == k cu 0.0 * u 6.283185307179586
        : f c ( float_cos a )
        : f s - 0.0 ( float_sin a )
        : V3 nr @ V3 { * . slope x c . slope y * . slope x s }
        : i _a ( part_vertex p @ V3 { * r0 c 0.0 * r0 s } nr u 1.0 )
        : i _b ( part_vertex p @ V3 { * r1 c h * r1 s } nr u 0.0 )
        ? < k cu {
            : i q * 2 k
            ? > r0 0.0 { ( part_tri p q + q 2 + q 3 ) } {}
            ? > r1 0.0 { ( part_tri p q + q 3 + q 1 ) } {}
            ? & <= r0 0.0 <= r1 0.0 {} {}
        } {}
        = k + k 1
    }
    ( __cap p r0 0.0 -1.0 cu )
    ( __cap p r1 h 1.0 cu )
    ^ p
}

@ shape_cylinder f r f h i n → Part { ^ ( shape_cone r r h n ) }

@ __cap inout Part p f r f y f up i cu → v {
    ? > r 0.0 {} { ^ }
    : V3 n @ V3 { 0.0 up 0.0 }
    : i mid ( part_vertex p @ V3 { 0.0 y 0.0 } n 0.5 0.5 )
    : ~ i k 0
    ~ <= k cu {
        : f a ? == k cu 0.0 * / # f k # f cu 6.283185307179586
        : f c ( float_cos a )
        : f s - 0.0 ( float_sin a )
        : i v ( part_vertex p @ V3 { * r c y * r s } n + 0.5 * 0.5 c + 0.5 * 0.5 * s up )
        ? > k 0 { ? > up 0.0 { ( part_tri p mid - v 1 v ) } { ( part_tri p mid v - v 1 ) } } {}
        = k + k 1
    }
}

// Around +Y: `r` to the middle of the tube, `q` the tube's own radius.
@ shape_torus f r f q i n i m → Part {
    : ~ Part p ( part_new -1 )
    : i cu ? < n 3 3 n
    : i cv ? < m 3 3 m
    : ~ i j 0
    ~ <= j cv {
        : f v / # f j # f cv
        : f b ? == j cv 0.0 * v 6.283185307179586
        : ~ i k 0
        ~ <= k cu {
            : f u / # f k # f cu
            : f a ? == k cu 0.0 * u 6.283185307179586
            : V3 d @ V3 { * ( float_cos b ) ( float_cos a ) ( float_sin b ) - 0.0 * ( float_cos b ) ( float_sin a ) }
            : f w + r * q ( float_cos b )
            : i _v ( part_vertex p @ V3 { * w ( float_cos a ) * q ( float_sin b ) - 0.0 * w ( float_sin a ) } d u - 1.0 v )
            = k + k 1
        }
        = j + j 1
    }
    = j 0
    ~ < j cv {
        : ~ i k 0
        ~ < k cu {
            : i a + * j + cu 1 k
            ( part_quad p a + a 1 + + a cu 2 + + a cu 1 )
            = k + k 1
        }
        = j + j 1
    }
    ^ p
}

// A ball without poles: an icosahedron, each face cut in four `depth` times.
@ shape_ico f r i depth → Part {
    : ~ Part p ( part_new -1 )
    : f g 1.618033988749895
    : ( Vec V3 ) c ( vec_new [V3] )
    ( vec_push [V3] c ( v3 -1.0 g 0.0 ) ) ( vec_push [V3] c ( v3 1.0 g 0.0 ) ) ( vec_push [V3] c ( v3 -1.0 - 0.0 g 0.0 ) ) ( vec_push [V3] c ( v3 1.0 - 0.0 g 0.0 ) )
    ( vec_push [V3] c ( v3 0.0 -1.0 g ) ) ( vec_push [V3] c ( v3 0.0 1.0 g ) ) ( vec_push [V3] c ( v3 0.0 -1.0 - 0.0 g ) ) ( vec_push [V3] c ( v3 0.0 1.0 - 0.0 g ) )
    ( vec_push [V3] c ( v3 g 0.0 -1.0 ) ) ( vec_push [V3] c ( v3 g 0.0 1.0 ) ) ( vec_push [V3] c ( v3 - 0.0 g 0.0 -1.0 ) ) ( vec_push [V3] c ( v3 - 0.0 g 0.0 1.0 ) )
    ~ q c { ( push3 . p pos q ) }
    : [i faces [i | 0 11 5 0 5 1 0 1 7 0 7 10 0 10 11 1 5 9 5 11 4 11 10 2 10 7 6 7 1 8 3 9 4 3 4 2 3 2 6 3 6 8 3 8 9 4 9 5 2 4 11 6 2 10 8 6 7 9 8 1]
    ~ x faces { ( vec_push [u32] . p idx # u32 x ) }
    : i times ? > depth 8 8 depth
    : ~ i d 0
    ~ < d times { = p ( part_split4 p ) = d + d 1 }
    : i n ( part_vertices p )
    : ~ i k 0
    ~ < k n {
        : V3 u ( v3_unit ( at3 . p pos k ) )
        ( put3 . p pos k ( v3_scale u r ) )
        ( push3 . p nrm u )
        ( push2 . p uv + 0.5 / ( float_atan2 - 0.0 . u z . u x ) 6.283185307179586 / ( float_atan2 ( float_sqrt - 1.0 ( f_min 1.0 * . u y . u y ) ) . u y ) PI )
        = k + k 1
    }
    ^ p
}

// A tube along a line of points, `radius k` thick at point k.
@ shape_tube ( Vec V3 ) line ( @ f i ) radius i n → Part {
    : ~ Part p ( part_new -1 )
    : i m ( vec_len [V3] line )
    : i cu ? < n 3 3 n
    ? < m 2 { ^ p } {}
    : ~ V3 x ( v3_zero )
    : ~ f len 0.0
    : ~ i j 0
    ~ < j m {
        : V3 a ( vec_at [V3] line ? > j 0 - j 1 0 )
        : V3 b ( vec_at [V3] line ? < j - m 1 + j 1 j )
        : V3 dir ( v3_unit ( v3_sub b a ) )
        // the frame is carried along, so that the tube does not twist
        = x ? == j 0 ( v3_basis_x dir ) ( v3_unit_or ( v3_mad x dir - 0.0 ( v3_dot x dir ) ) ( v3_basis_x dir ) )
        : V3 y ( v3_cross dir x )
        ? > j 0 { = len + len ( v3_dist ( vec_at [V3] line j ) a ) } {}
        : f r ( radius j )
        : ~ i k 0
        ~ <= k cu {
            : f an ? == k cu 0.0 * / # f k # f cu 6.283185307179586
            : V3 d ( v3_add ( v3_scale x ( float_cos an ) ) ( v3_scale y ( float_sin an ) ) )
            : i _v ( part_vertex p ( v3_mad ( vec_at [V3] line j ) d r ) d / # f k # f cu len )
            ? & > j 0 < k cu {
                : i q + * - j 1 + cu 1 k
                ( part_quad p q + q 1 + + q cu 2 + + q cu 1 )
            } {}
            = k + k 1
        }
        = j + j 1
    }
    ^ p
}

// A line (x, y) turned around +Y: a vase, a wheel. x is the radius.
@ shape_lathe ( Vec V2 ) line i n → Part {
    : i m ( vec_len [V2] line )
    ? < m 2 { ^ ( part_new -1 ) } {}
    ^ ( shape_grid n - m 1 \ f u f v → V3 {
        : V2 q ( vec_at [V2] line # i ( float_round * v # f - m 1 ) )
        : f a * u 6.283185307179586
        ^ @ V3 { * . q x ( float_cos a ) . q y - 0.0 * . q x ( float_sin a ) }
    } )
}
