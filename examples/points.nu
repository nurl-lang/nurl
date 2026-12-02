// points.nu — points on a grid: a struct, an option, and a search
//
// Demonstrates:
//   - A struct built with `@ Point { x y }` and read by field
//   - An option (`?i`) returned for "no answer" and matched with `??`
//   - Functions taking a struct by value
//
// Build & run:
//   ./nurl.sh examples/points.nu points && ./points

: Point { i x i y }

// The taxicab distance between two points.
@ dist Point a Point b → i {
    : i dx - . a x . b x
    : i dy - . a y . b y
    : i ax ? < dx 0 { - 0 dx } { dx }
    : i ay ? < dy 0 { - 0 dy } { dy }
    ^ + ax ay
}

// The first k in 1..n whose point (k, k*k mod 7) lies within d of p, if any.
@ near Point p i n i d → ?i {
    : ~ i k 1
    ~ <= k n {
        : Point q @ Point { k % * k k 7 }
        ? <= ( dist p q ) d { ^ @ ?i { T k } } {}
        = k + k 1
    }
    ^ @ ?i { F }
}

@ main → i {
    : Point o @ Point { 0 0 }
    : Point p @ Point { 3 4 }
    ( nurl_print `distance (0,0)-(3,4) = ` )
    ( nurl_println_int ( dist o p ) )
    : ?i a ( near p 10 2 )
    ?? a {
        T k → { ( nurl_print `first near point: k = ` ) ( nurl_println_int k ) }
        F → { ( nurl_println `no point near` ) }
    }
    : ?i b ( near o 3 0 )
    ?? b {
        T k → { ( nurl_print `at the origin: k = ` ) ( nurl_println_int k ) }
        F → { ( nurl_println `none at the origin` ) }
    }
    ^ 0
}
