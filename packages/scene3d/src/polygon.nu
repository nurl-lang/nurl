// scene3d/polygon.nu — flat polygons cut into triangles.

$ `stdlib/core/vec.nu`
$ `deps/vmath/src/vec.nu`

// x as a whole number from lo to hi; lo for a number that is none.
inline @ whole_within f x i lo i hi → i { ^ ? & >= x # f lo <= x # f hi # i x ? > x # f hi hi lo }

// Which side of the way from a to b the point c is on: > 0 to the left.
inline @ __side V2 a V2 b V2 c → f { ^ - * - . b x . a x - . c y . a y * - . b y . a y - . c x . a x }

// Some corners of a polygon in the cells of a grid, for asking which are near.
: CornerGrid { f x f y f per i n ( Vec i ) at ( Vec i ) list }

@ __cell CornerGrid g f v f lo → i { ^ ( whole_within * - v lo . g per 0 - . g n 1 ) }

@ __grid ( Vec V2 ) p ( Vec i ) some → CornerGrid {
    : ~ V2 lo ( v2 1.0e300 1.0e300 )
    : ~ V2 hi ( v2 -1.0e300 -1.0e300 )
    ~ q p { = lo ( v2 ( f_min . lo x . q x ) ( f_min . lo y . q y ) ) = hi ( v2 ( f_max . hi x . q x ) ( f_max . hi y . q y ) ) }
    : i m ( vec_len [i] some )
    : i n + 1 # i ( float_sqrt # f m )
    : f size ( f_max - . hi x . lo x - . hi y . lo y )
    : ~ CornerGrid g @ CornerGrid { . lo x . lo y ? > size 0.0 / # f n size 0.0 n ( vec_zeroed [i] + 1 * n n ) ( vec_zeroed [i] m ) }
    ~ k some { : i c + 1 ( __cell_of g ( vec_at [V2] p k ) ) ( vec_put [i] . g at c + 1 ( vec_at [i] . g at c ) ) }
    : ~ i c 0
    ~ < c * n n { ( vec_put [i] . g at + c 1 + ( vec_at [i] . g at c ) ( vec_at [i] . g at + c 1 ) ) = c + c 1 }
    : ( Vec i ) fill ( vec_clone [i] . g at )
    ~ k some {
        : i d ( __cell_of g ( vec_at [V2] p k ) )
        ( vec_put [i] . g list ( vec_at [i] fill d ) k )
        ( vec_put [i] fill d + 1 ( vec_at [i] fill d ) )
    }
    ^ g
}

@ __cell_of CornerGrid g V2 q → i { ^ + * . g n ( __cell g . q y . g y ) ( __cell g . q x . g x ) }

// Does a corner of the grid that is still there lie in the triangle a b c? On
// the side from c to a counts as inside, on the other two not.
@ __holds_corner CornerGrid g ( Vec V2 ) p ( Vec b ) gone i a i b0 i c inout i work → b {
    : V2 pa ( vec_at [V2] p a )
    : V2 pb ( vec_at [V2] p b0 )
    : V2 pc ( vec_at [V2] p c )
    : i x0 ( __cell g ( f_min . pa x ( f_min . pb x . pc x ) ) . g x )
    : i x1 ( __cell g ( f_max . pa x ( f_max . pb x . pc x ) ) . g x )
    : i y1 ( __cell g ( f_max . pa y ( f_max . pb y . pc y ) ) . g y )
    : ~ i y ( __cell g ( f_min . pa y ( f_min . pb y . pc y ) ) . g y )
    ~ <= y y1 {
        // (the cells of a row lie one after the other)
        : i to ( vec_at [i] . g at + 1 + * y . g n x1 )
        : ~ i k ( vec_at [i] . g at + * y . g n x0 )
        = work - - work 1 - to k
        ~ < k to {
            : i o ( vec_at [i] . g list k )
            ? | | | ( vec_at [b] gone o ) == o a == o b0 == o c {} {
                : V2 q ( vec_at [V2] p o )
                ? & & > ( __side pa pb q ) 0.0 > ( __side pb pc q ) 0.0 >= ( __side pc pa q ) 0.0 { ^ T } {}
            }
            = k + k 1
        }
        = y + y 1
    }
    ^ F
}

// The triangles of a flat polygon seen against u, three numbers each into
// `line`: ears cut off one by one, held back only by the corners that turn
// inwards. A polygon may touch itself (a hole joined to its rim does). `work` is
// what may still be spent on polygons that cross themselves; when it is gone
// the rest is cut as it comes.
@ polygon_cut ( Vec V3 ) line V3 u inout i work → ( Vec i ) {
    : i n ( vec_len [V3] line )
    : V3 ax ( v3_basis_x u )
    : V3 ay ( v3_cross u ax )
    : ( Vec V2 ) p ( vec_with_cap [V2] n )
    ~ q line { : V3 d ( v3_sub q ( vec_at [V3] line 0 ) ) ( vec_push [V2] p ( v2 ( v3_dot d ax ) ( v3_dot d ay ) ) ) }
    : ( Vec i ) out ( vec_with_cap [i] * 3 n )
    : ( Vec i ) next ( vec_with_cap [i] n )
    : ( Vec i ) prev ( vec_with_cap [i] n )
    : ( Vec i ) inward ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        : i a % + k - n 1 n
        : i c % + k 1 n
        ( vec_push [i] next c )
        ( vec_push [i] prev a )
        ? > ( __side ( vec_at [V2] p a ) ( vec_at [V2] p k ) ( vec_at [V2] p c ) ) 0.0 {} { ( vec_push [i] inward k ) }
        = k + k 1
    }
    : CornerGrid g ( __grid p inward )
    : ( Vec b ) gone ( vec_zeroed [b] n )
    : ~ i at 0
    : ~ i left n
    : ~ i idle 0
    ~ > left 3 {
        : i a ( vec_at [i] prev at )
        : i c ( vec_at [i] next at )
        : f turn ( __side ( vec_at [V2] p a ) ( vec_at [V2] p at ) ( vec_at [V2] p c ) )
        : b ear & > turn 0.0 | <= work 0 ! ( __holds_corner g p gone a at c work )
        = work - work 1
        // (a corner on a straight side goes when no ear is left without it)
        ? | | | ear & > idle left == turn 0.0 > idle * 2 left <= work 0 {
            ( vec_push [i] out a ) ( vec_push [i] out at ) ( vec_push [i] out c )
            ( vec_put [b] gone at T )
            ( vec_put [i] next a c )
            ( vec_put [i] prev c a )
            = left - left 1
            = idle 0
            = at ( vec_at [i] next c )
        } { = at c = idle + idle 1 }
    }
    ( vec_push [i] out ( vec_at [i] prev at ) ) ( vec_push [i] out at ) ( vec_push [i] out ( vec_at [i] next at ) )
    ^ out
}

// What polygon_triangles may spend on a polygon that crosses itself.
: i __WORK 100000000

// The triangles of a flat polygon, three numbers each into `line`, its corners in
// order. It may turn inwards and touch itself.
@ polygon_triangles ( Vec V3 ) line → ( Vec i ) {
    : i n ( vec_len [V3] line )
    ? < n 3 { ^ ( vec_new [i] ) } {}
    // its normal, by Newell: right where a corner turns inwards, too
    : V3 o ( vec_at [V3] line 0 )
    : ~ V3 nr ( v3_zero )
    : ~ i k 1
    ~ < + k 1 n {
        = nr ( v3_add nr ( v3_cross ( v3_sub ( vec_at [V3] line k ) o ) ( v3_sub ( vec_at [V3] line + k 1 ) o ) ) )
        = k + k 1
    }
    : ~ i work __WORK
    ^ ( polygon_cut line ( v3_unit_or nr ( v3_zero ) ) work )
}
