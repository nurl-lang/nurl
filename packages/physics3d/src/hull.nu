// physics3d/hull.nu — the convex hull of a set of points.
//
// The points are laid on a grid of 2²⁰ steps over the largest side of their box,
// where the volume of a tetrahedron is an exact whole number: which side of a
// face a point is on is never in doubt, so the hull is closed and convex
// whatever the points are like (many in one plane, many alike, a sliver).
// Then the triangles that lie in one plane are joined to polygons.
//
//   ( hull_of pts most )   → !Hull String

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `num.nu`

// `loops` holds the vertices of face after face, counter-clockwise from the
// outside; `starts` where each begins, and one more.
: Hull { ( Vec V3 ) verts ( Vec i ) loops ( Vec i ) starts ( Vec V3 ) normals ( Vec f ) offsets }

// The builder's triangles: nine numbers each — corners a b c, the neighbours
// across ab, bc, ca, the first point outside (-1: none), alive, visited.
: HullWork { ( Vec i ) q ( Vec i ) tri ( Vec i ) next ( Vec i ) dist }

inline @ __hq ( Vec i ) q i k i a → i { ^ ( vec_at [i] q + * 3 k a ) }

// Six times the volume of a b c d: above 0 where d is outside of a b c.
@ __side ( Vec i ) q i a i b i c i d → i {
    : i ax ( __hq q a 0 )
    : i ay ( __hq q a 1 )
    : i az ( __hq q a 2 )
    : i ux - ( __hq q b 0 ) ax
    : i uy - ( __hq q b 1 ) ay
    : i uz - ( __hq q b 2 ) az
    : i vx - ( __hq q c 0 ) ax
    : i vy - ( __hq q c 1 ) ay
    : i vz - ( __hq q c 2 ) az
    : i nx - * uy vz * uz vy
    : i ny - * uz vx * ux vz
    : i nz - * ux vy * uy vx
    ^ + + * nx - ( __hq q d 0 ) ax * ny - ( __hq q d 1 ) ay * nz - ( __hq q d 2 ) az
}

// How far d is from the plane of the triangle, in steps.
@ __height ( Vec i ) q i a i b i c i d → f {
    : V3 u @ V3 { # f - ( __hq q b 0 ) ( __hq q a 0 ) # f - ( __hq q b 1 ) ( __hq q a 1 ) # f - ( __hq q b 2 ) ( __hq q a 2 ) }
    : V3 v @ V3 { # f - ( __hq q c 0 ) ( __hq q a 0 ) # f - ( __hq q c 1 ) ( __hq q a 1 ) # f - ( __hq q c 2 ) ( __hq q a 2 ) }
    : f l ( v3_len ( v3_cross u v ) )
    ^ ? > l 0.0 / # f ( __side q a b c d ) l 0.0
}

@ __tri_add HullWork w i a i b i c → i {
    : i k / ( vec_len [i] . w tri ) 9
    ( vec_push [i] . w tri a ) ( vec_push [i] . w tri b ) ( vec_push [i] . w tri c )
    ( vec_push [i] . w tri -1 ) ( vec_push [i] . w tri -1 ) ( vec_push [i] . w tri -1 )
    ( vec_push [i] . w tri -1 ) ( vec_push [i] . w tri 1 ) ( vec_push [i] . w tri 0 )
    ^ k
}

inline @ __t HullWork w i k i a → i { ^ ( vec_at [i] . w tri + * 9 k a ) }

inline @ __tset HullWork w i k i a i x → v { ( vec_put [i] . w tri + * 9 k a x ) }

// The corner of triangle k from which the edge to its neighbour `of` runs.
@ __edge_to HullWork w i k i of → i { ^ ? == ( __t w k 3 ) of 0 ? == ( __t w k 4 ) of 1 2 }

// Puts point p on the list of the first of the triangles from..to it is outside of.
@ __place HullWork w i p i from i to → v {
    : ~ i k from
    ~ < k to {
        ? > ( __side . w q ( __t w k 0 ) ( __t w k 1 ) ( __t w k 2 ) p ) 0 {
            ( vec_put [i] . w next p ( __t w k 6 ) )
            ( __tset w k 6 p )
            ^
        } {}
        = k + k 1
    }
}

@ __no s why → !Hull String { ^ @ !Hull String { F ( string_from why ) } }

@ hull_of ( Vec V3 ) pts i most → !Hull String {
    : i n ( vec_len [V3] pts )
    ? < n 4 { ^ ( __no `a hull needs four points` ) } {}
    ? > n 1000000 { ^ ( __no `more than a million points for a hull` ) } {}
    : ~ Box3 bx ( box3_none )
    : ~ i k 0
    ~ < k n {
        : V3 p ( vec_at [V3] pts k )
        ? ( v3_within p 1.0e6 ) {} { ^ ( __no `a point of the hull is not a number, or further than 1000 km away` ) }
        = bx ( box3_grow bx p )
        = k + k 1
    }
    : V3 sz ( box3_size bx )
    : f big ( f_max . sz x ( f_max . sz y . sz z ) )
    ? > big 1.0e-5 {} { ^ ( __no `the points of the hull are all in one place` ) }
    : f to / 1048575.0 big
    : HullWork w @ HullWork { ( vec_with_cap [i] * 3 n ) ( vec_new [i] ) ( vec_with_cap [i] n ) ( vec_new [i] ) }
    = k 0
    ~ < k n {
        : V3 p ( v3_scale ( v3_sub ( vec_at [V3] pts k ) . bx lo ) to )
        ( vec_push [i] . w q ( _nearest_i . p x ) ) ( vec_push [i] . w q ( _nearest_i . p y ) ) ( vec_push [i] . w q ( _nearest_i . p z ) )
        ( vec_push [i] . w next -1 )
        = k + k 1
    }
    // A first tetrahedron: two points far apart, the furthest from their line,
    // the furthest from that plane.
    : ~ i a 0
    : ~ i b 0
    : ~ f best -1.0
    : i ax ? & >= . sz x . sz y >= . sz x . sz z 0 ? >= . sz y . sz z 1 2
    = k 1
    ~ < k n {
        ? < ( __hq . w q k ax ) ( __hq . w q a ax ) { = a k } {}
        ? > ( __hq . w q k ax ) ( __hq . w q b ax ) { = b k } {}
        = k + k 1
    }
    : V3 pa ( vec_at [V3] pts a )
    : V3 ab ( v3_unit ( v3_sub ( vec_at [V3] pts b ) pa ) )
    : ~ i c -1
    = k 0
    ~ < k n {
        : f d ( v3_len ( v3_cross ab ( v3_sub ( vec_at [V3] pts k ) pa ) ) )
        ? > d best { = best d = c k } {}
        = k + k 1
    }
    ? > best * 1.0e-4 big {} { ^ ( __no `the points of the hull are all on one line` ) }
    : ~ i d -1
    = best 0.0
    = k 0
    ~ < k n {
        : f h ( float_abs ( __height . w q a b c k ) )
        ? > h best { = best h = d k } {}
        = k + k 1
    }
    ? & >= d 0 > best 100.0 {} { ^ ( __no `the points of the hull are all in one plane` ) }
    ? > ( __side . w q a b c d ) 0 { : i t b = b c = c t } {}
    : i _0 ( __tri_add w a b c )
    : i _1 ( __tri_add w a d b )
    : i _2 ( __tri_add w b d c )
    : i _3 ( __tri_add w c d a )
    ( __tset w 0 3 1 ) ( __tset w 0 4 2 ) ( __tset w 0 5 3 )
    ( __tset w 1 3 3 ) ( __tset w 1 4 2 ) ( __tset w 1 5 0 )
    ( __tset w 2 3 1 ) ( __tset w 2 4 3 ) ( __tset w 2 5 0 )
    ( __tset w 3 3 2 ) ( __tset w 3 4 1 ) ( __tset w 3 5 0 )
    = k 0
    ~ < k n { ( __place w k 0 4 ) = k + k 1 }
    // Always the point that sticks out furthest, so that a hull cut off at
    // `most` vertices is the best of that many.
    : ~ i verts 4
    : ( Vec i ) stack ( vec_new [i] )
    : ( Vec i ) rim ( vec_new [i] )
    : ( Vec f ) far ( vec_new [f] )
    : ( Vec i ) who ( vec_new [i] )
    ~ < verts most {
        : i nt / ( vec_len [i] . w tri ) 9
        // the furthest point of each new triangle
        ~ < ( vec_len [f] far ) nt {
            : i t ( vec_len [f] far )
            : ~ f h -1.0
            : ~ i at -1
            : ~ i p ( __t w t 6 )
            ~ >= p 0 {
                : f x ( __height . w q ( __t w t 0 ) ( __t w t 1 ) ( __t w t 2 ) p )
                ? > x h { = h x = at p } {}
                = p ( vec_at [i] . w next p )
            }
            ( vec_push [f] far h ) ( vec_push [i] who at )
        }
        : ~ i t -1
        : ~ f h 0.75
        = k 0
        ~ < k nt {
            ? & > ( vec_at [f] far k ) h == 1 ( __t w k 7 ) { = h ( vec_at [f] far k ) = t k } {}
            = k + k 1
        }
        ? < t 0 { break } {}
        : i p ( vec_at [i] who t )
        // every triangle p sees goes
        ( vec_clear [i] stack ) ( vec_clear [i] rim )
        ( vec_push [i] stack t )
        ( __tset w t 7 0 )
        : ~ i s 0
        ~ < s ( vec_len [i] stack ) {
            : i x ( vec_at [i] stack s )
            : ~ i e 0
            ~ < e 3 {
                : i y ( __t w x + 3 e )
                ? == 1 ( __t w y 7 ) {
                    ? > ( __side . w q ( __t w y 0 ) ( __t w y 1 ) ( __t w y 2 ) p ) 0 {
                        ( __tset w y 7 0 ) ( vec_push [i] stack y )
                    } {
                        // an edge of the rim: from, to, the triangle behind it, its edge
                        ( vec_push [i] rim ( __t w x e ) ) ( vec_push [i] rim ( __t w x % + e 1 3 ) )
                        ( vec_push [i] rim y ) ( vec_push [i] rim ( __edge_to w y x ) )
                    }
                } {}
                = e + e 1
            }
            = s + s 1
        }
        : i m / ( vec_len [i] rim ) 4
        = k 0
        ~ < k m {
            : i nk ( __tri_add w ( vec_at [i] rim * 4 k ) ( vec_at [i] rim + * 4 k 1 ) p )
            : i y ( vec_at [i] rim + * 4 k 2 )
            ( __tset w nk 3 y )
            ( __tset w y + 3 ( vec_at [i] rim + * 4 k 3 ) nk )
            = k + k 1
        }
        = k 0
        ~ < k m {
            : ~ i j 0
            ~ < j m {
                ? == ( __t w + nt j 0 ) ( __t w + nt k 1 ) { ( __tset w + nt k 4 + nt j ) ( __tset w + nt j 5 + nt k ) } {}
                = j + j 1
            }
            = k + k 1
        }
        // the points outside of what went find a new triangle or are inside
        = s 0
        ~ < s ( vec_len [i] stack ) {
            : i x ( vec_at [i] stack s )
            : ~ i o ( __t w x 6 )
            ~ >= o 0 {
                : i after ( vec_at [i] . w next o )
                ? != o p { ( __place w o nt + nt m ) } {}
                = o after
            }
            ( __tset w x 6 -1 )
            = s + s 1
        }
        = verts + verts 1
    }
    ^ ( __hull_faces pts w )
}

@ __corner_normal ( Vec V3 ) pts HullWork w i t → V3 {
    : V3 a ( vec_at [V3] pts ( __t w t 0 ) )
    ^ ( v3_cross ( v3_sub ( vec_at [V3] pts ( __t w t 1 ) ) a ) ( v3_sub ( vec_at [V3] pts ( __t w t 2 ) ) a ) )
}

// The triangles that lie in one plane as one face.
@ __hull_faces ( Vec V3 ) pts HullWork w → !Hull String {
    : i nt / ( vec_len [i] . w tri ) 9
    : ( Vec i ) order ( vec_new [i] )
    : ( Vec f ) area ( vec_new [f] )
    : ~ i k 0
    ~ < k nt { ( vec_push [f] area ( v3_len ( __corner_normal pts w k ) ) ) = k + k 1 }
    // from the largest triangle on, so that a sliver never decides a plane
    ~ T {
        : ~ i at -1
        : ~ f most -1.0
        = k 0
        ~ < k nt { ? & & == 1 ( __t w k 7 ) == 0 ( __t w k 8 ) > ( vec_at [f] area k ) most { = most ( vec_at [f] area k ) = at k } {} = k + k 1 }
        ? < at 0 { break } {}
        ( __tset w at 8 1 )
        ( vec_push [i] order at )
        : V3 n ( v3_unit ( __corner_normal pts w at ) )
        : ( Vec i ) face ( vec_new [i] )
        ( vec_push [i] face at )
        : ~ i s 0
        ~ < s ( vec_len [i] face ) {
            : i x ( vec_at [i] face s )
            : ~ i e 0
            ~ < e 3 {
                : i y ( __t w x + 3 e )
                ? == 0 ( __t w y 8 ) {
                    : V3 m ( __corner_normal pts w y )
                    : f l ( v3_len m )
                    ? | <= l * 1.0e-9 most > ( v3_dot m n ) * 0.99999 l { ( __tset w y 8 + at 2 ) ( vec_push [i] face y ) } {}
                } {}
                = e + e 1
            }
            = s + s 1
        }
        ( __tset w at 8 + at 2 )
    }
    : Hull h @ Hull { ( vec_new [V3] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [V3] ) ( vec_new [f] ) }
    : ( Vec i ) of ( vec_new [i] )
    = k 0
    ~ < k ( vec_len [V3] pts ) { ( vec_push [i] of -1 ) = k + k 1 }
    : ( Vec i ) after ( vec_clone [i] of )
    ( vec_push [i] . h starts 0 )
    : ~ i o 0
    ~ < o ( vec_len [i] order ) {
        : i seed ( vec_at [i] order o )
        : i mark + seed 2
        // the border: edges whose other side is another face
        : ~ i first -1
        : ~ i edges 0
        = k 0
        ~ < k nt {
            ? & == 1 ( __t w k 7 ) == mark ( __t w k 8 ) {
                : ~ i e 0
                ~ < e 3 {
                    ? != mark ( __t w ( __t w k + 3 e ) 8 ) {
                        ( vec_put [i] after ( __t w k e ) ( __t w k % + e 1 3 ) )
                        ? < first 0 { = first ( __t w k e ) } {}
                        = edges + edges 1
                    } {}
                    = e + e 1
                }
            } {}
            = k + k 1
        }
        : ( Vec i ) round ( vec_new [i] )
        : ~ i p first
        : ~ i left edges
        ~ & > left 0 >= p 0 {
            ( vec_push [i] round p )
            = p ( vec_at [i] after p )
            = left - left 1
            ? == p first { break } {}
        }
        // corners that lie on a straight edge are no corners of this face
        : V3 n ( v3_unit ( __corner_normal pts w seed ) )
        : ( Vec i ) kept ( vec_new [i] )
        : i nr ( vec_len [i] round )
        = k 0
        ~ < k nr {
            : V3 q ( vec_at [V3] pts ( vec_at [i] round k ) )
            : V3 u ( v3_unit ( v3_sub q ( vec_at [V3] pts ( vec_at [i] round % + k - nr 1 nr ) ) ) )
            : V3 v ( v3_unit ( v3_sub ( vec_at [V3] pts ( vec_at [i] round % + k 1 nr ) ) q ) )
            ? > ( v3_dot n ( v3_cross u v ) ) 1.0e-6 { ( vec_push [i] kept ( vec_at [i] round k ) ) } {}
            = k + k 1
        }
        ? >= ( vec_len [i] kept ) 3 {
            : ~ f off -1.0e300
            ~ x kept {
                ? < ( vec_at [i] of x ) 0 { ( vec_put [i] of x ( vec_len [V3] . h verts ) ) ( vec_push [V3] . h verts ( vec_at [V3] pts x ) ) } {}
                ( vec_push [i] . h loops ( vec_at [i] of x ) )
                = off ( f_max off ( v3_dot n ( vec_at [V3] pts x ) ) )
            }
            ( vec_push [i] . h starts ( vec_len [i] . h loops ) )
            ( vec_push [V3] . h normals n )
            ( vec_push [f] . h offsets off )
        } {}
        = o + o 1
    }
    ? | < ( vec_len [V3] . h normals ) 4 < ( vec_len [V3] . h verts ) 4 { ^ ( __no `the hull is too thin to be a body` ) } {}
    ^ @ !Hull String { T h }
}

: Bulk { f volume V3 mid Sym3 inertia }

// Volume, centre and inertia about the centre at density 1.
@ hull_bulk Hull h → Bulk {
    : V3 o ( vec_at [V3] . h verts 0 )
    : ~ f vol 0.0
    : ~ V3 m ( v3_zero )
    : ~ Sym3 c ( sym_zero )
    : ~ i k 0
    ~ < k ( vec_len [V3] . h normals ) {
        : i s ( vec_at [i] . h starts k )
        : i e ( vec_at [i] . h starts + k 1 )
        : V3 a ( v3_sub ( vec_at [V3] . h verts ( vec_at [i] . h loops s ) ) o )
        : ~ i j + s 2
        ~ < j e {
            : V3 b ( v3_sub ( vec_at [V3] . h verts ( vec_at [i] . h loops - j 1 ) ) o )
            : V3 d ( v3_sub ( vec_at [V3] . h verts ( vec_at [i] . h loops j ) ) o )
            : f v ( v3_dot a ( v3_cross b d ) )
            : V3 g ( v3_add a ( v3_add b d ) )
            = vol + vol v
            = m ( v3_mad m g v )
            // ∫ x xᵀ over the tetrahedron: v/120 · (g gᵀ + a aᵀ + b bᵀ + d dᵀ)
            = c ( sym_add c ( sym_scale ( sym_add ( __outer g ) ( sym_add ( __outer a ) ( sym_add ( __outer b ) ( __outer d ) ) ) ) v ) )
            = j + j 1
        }
        = k + k 1
    }
    : f v / vol 6.0
    ? > v 0.0 {} { ^ @ Bulk { 0.0 o ( sym_zero ) } }
    : V3 mid ( v3_scale m / 1.0 * 4.0 vol )
    : Sym3 xx ( sym_add ( sym_scale c / 1.0 120.0 ) ( sym_scale ( __outer mid ) - 0.0 v ) )
    ^ @ Bulk { v ( v3_add mid o ) @ Sym3 { + . xx yy . xx zz - 0.0 . xx xy - 0.0 . xx xz + . xx xx . xx zz - 0.0 . xx yz + . xx xx . xx yy } }
}

@ __outer V3 a → Sym3 { ^ @ Sym3 { * . a x . a x * . a x . a y * . a x . a z * . a y . a y * . a y . a z * . a z . a z } }
