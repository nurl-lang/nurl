// model3d/fbx_keys.nu — movement that is known at every moment, as keys with
// straight lines between them: what FBX's curves and USD's transform stacks
// become. Keys are put where the movement has its own, and between those
// wherever a straight line would miss it.

$ `stdlib/core/vec.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`

// How many numbers the keys of a whole scene may still have. `over`: more was
// asked for, so what was made is not all.
: KeyRoom { i left b over }

// Room for a file of `size` bytes: a quarter of a GB, and 64 bytes a byte.
@ key_room i size → KeyRoom { ^ @ KeyRoom { + 33554432 * 8 size F } }

: s KEYS_OVER `its animation unfolds to far more keys than the file holds`

@ key_may inout KeyRoom room i n → b {
    ? | . room over > n . room left { = . room over T ^ F } {}
    = . room left - . room left n
    ^ T
}

// Sorted, each moment once; those closer than a microsecond are one.
@ key_times ( Vec f ) t → ( Vec f ) {
    // (a time that is no number has no place among the others)
    : ( Vec f ) v ( vec_filter [f] t \ f x → b { ^ < ( float_abs x ) 1.0e12 } )
    ( __sort v )
    : ( Vec f ) out ( vec_with_cap [f] ( vec_len [f] v ) )
    ~ x v {
        : i n ( vec_len [f] out )
        ? & > n 0 < - x ( vec_at [f] out - n 1 ) 1.0e-6 {} { ( vec_push [f] out x ) }
    }
    ^ out
}

// (runs that are in order already are merged, so sorted lists cost one look)
@ __sort ( Vec f ) v → v {
    : i n ( vec_len [f] v )
    : ( Slice f ) a ( slice_from_vec [f] v )
    : ( Vec f ) spare ( vec_zeroed [f] n )
    : ( Slice f ) b ( slice_from_vec [f] spare )
    : ~ b going T
    ~ going {
        = going F
        : ~ i at 0
        ~ < at n {
            : i mid ( __run a at )
            ? >= mid n { = at n } {
                : i end ( __run a mid )
                = going T
                : ~ i i0 at
                : ~ i j mid
                : ~ i k at
                ~ < k end {
                    ? | >= j end & < i0 mid <= ( slice_at [f] a i0 ) ( slice_at [f] a j ) { ( slice_put [f] b k ( slice_at [f] a i0 ) ) = i0 + i0 1 } { ( slice_put [f] b k ( slice_at [f] a j ) ) = j + j 1 }
                    = k + k 1
                }
                = k at
                ~ < k end { ( slice_put [f] a k ( slice_at [f] b k ) ) = k + k 1 }
                = at end
            }
        }
    }
}

@ __run ( Slice f ) a i from → i {
    : i n ( slice_len [f] a )
    : ~ i k + from 1
    ~ & < k n >= ( slice_at [f] a k ) ( slice_at [f] a - k 1 ) { = k + k 1 }
    ^ k
}

// Times and as many numbers for each as `width`.
: Keys { ( Vec f ) t ( Vec f ) v }

// How far the numbers of `x` are from what a straight line between `a` and `b`
// gives at `u`, in units of what may be missed. `turn`: of every ten numbers 3 …
// 6 are a rotation.
@ __miss ( Vec f ) a ( Vec f ) b ( Vec f ) x f u i width b turn f size → f {
    : ~ f worst 0.0
    : ~ i k 0
    ~ < k width {
        ? & turn ( __turns k ) {} {
            : f p ( vec_at [f] a k )
            : f q ( vec_at [f] b k )
            : f d ( float_abs - ( vec_at [f] x k ) ( f_lerp p q u ) )
            : f may + * 2.0e-5 + ( float_abs p ) ( float_abs q ) * 1.0e-5 size
            = worst ( f_max worst / d + may 1.0e-9 )
        }
        = k + k 1
    }
    ? turn {
        = k 3
        ~ < k width {
            : f d ( float_abs ( quat_dot ( quat_slerp ( _quat_from a k ) ( _quat_from b k ) u ) ( _quat_from x k ) ) )
            // (1 - cos of half the angle; a twentieth of a degree is let go)
            = worst ( f_max worst / - 1.0 d 1.0e-7 )
            = k + k 10
        }
    } {}
    ^ worst
}

inline @ __turns i k → b { : i j % k 10 ^ & >= j 3 < j 7 }

@ _quat_from ( Vec f ) v i k → Quat { ^ @ Quat { ( vec_at [f] v k ) ( vec_at [f] v + k 1 ) ( vec_at [f] v + k 2 ) ( vec_at [f] v + k 3 ) } }

// Keys for `at` (which gives `width` numbers for a moment) at the times given
// and between them. None where there is no room for those that are given.
@ keys_make ( Vec f ) times i width b turn inout KeyRoom room ( @ ( Vec f ) f ) at → Keys {
    : ( Vec f ) t ( key_times times )
    : ( Vec f ) ot ( vec_new [f] )
    : ( Vec f ) ov ( vec_new [f] )
    : i n ( vec_len [f] t )
    ? | == n 0 ! ( key_may room * n + 1 width ) { ^ @ Keys { ot ov } } {}
    : ~ ( Vec f ) prev ( at ( vec_at [f] t 0 ) )
    ( __add ot ov ( vec_at [f] t 0 ) prev )
    : ~ i k 1
    ~ < k n {
        : ( Vec f ) next ( at ( vec_at [f] t k ) )
        ( __between ot ov ( vec_at [f] t - k 1 ) prev ( vec_at [f] t k ) next width turn 0 room at )
        ( __add ot ov ( vec_at [f] t k ) next )
        = prev next
        = k + k 1
    }
    ^ @ Keys { ot ov }
}

@ __add ( Vec f ) t ( Vec f ) v f when ( Vec f ) x → v { ( vec_push [f] t when ) ( vec_extend [f] v x ) }

// The keys that lie between two that are there already.
@ __between ( Vec f ) t ( Vec f ) v f t0 ( Vec f ) a f t1 ( Vec f ) b i width b turn i deep inout KeyRoom room ( @ ( Vec f ) f ) at → v {
    : f d - t1 t0
    ? | | < d 2.0e-3 >= deep 8 . room over { ^ } {}
    : ~ f size 0.0
    : ~ i k 0
    ~ < k width { ? & turn ( __turns k ) {} { = size ( f_max size ( float_abs - ( vec_at [f] a k ) ( vec_at [f] b k ) ) ) } = k + k 1 }
    : f tm + t0 * 0.5 d
    : ( Vec f ) mid ( at tm )
    ? <= ( __miss a b mid 0.5 width turn size ) 1.0 {
        ? & <= ( __miss a b ( at + t0 * 0.2187 d ) 0.2187 width turn size ) 1.0 <= ( __miss a b ( at + t0 * 0.7691 d ) 0.7691 width turn size ) 1.0 { ^ } {}
    } {}
    ? ( key_may room + 1 width ) {} { ^ }
    ( __between t v t0 a tm mid width turn + deep 1 room at )
    ( __add t v tm mid )
    ( __between t v tm mid t1 b width turn + deep 1 room at )
}

@ _trs_numbers Trs r → ( Vec f ) {
    : ( Vec f ) o ( vec_with_cap [f] 10 )
    ( vec_push [f] o . . r t x ) ( vec_push [f] o . . r t y ) ( vec_push [f] o . . r t z )
    ( vec_push [f] o . . r r x ) ( vec_push [f] o . . r r y ) ( vec_push [f] o . . r r z ) ( vec_push [f] o . . r r w )
    ( vec_push [f] o . . r s x ) ( vec_push [f] o . . r s y ) ( vec_push [f] o . . r s z )
    ^ o
}

@ _trs_of ( Vec f ) v i k → Trs {
    ^ @ Trs {
        @ V3 { ( vec_at [f] v k ) ( vec_at [f] v + k 1 ) ( vec_at [f] v + k 2 ) } ( _quat_from v + k 3 )
        @ V3 { ( vec_at [f] v + k 7 ) ( vec_at [f] v + k 8 ) ( vec_at [f] v + k 9 ) }
    }
}

// The numbers from … to - 1 of each key as a motion of `node`; nothing where
// they stay at `rest`, one key where they stay elsewhere.
@ __motion Keys k i from i to i node Moves what ( Vec f ) rest ( Vec Motion ) into → v {
    : i n ( vec_len [f] . k t )
    : ~ b still T
    : ~ b there T
    : ~ i j 0
    ~ < j n {
        : ~ i c from
        ~ < c to {
            : f x ( vec_at [f] . k v + * 10 j c )
            ? > ( float_abs - x ( vec_at [f] . k v c ) ) 1.0e-9 { = still F } {}
            ? > ( float_abs - x ( vec_at [f] rest c ) ) 1.0e-9 { = there F } {}
            = c + c 1
        }
        = j + j 1
    }
    ? | there == n 0 { ^ } {}
    : i m ? still 1 n
    : ( Vec f ) t ( vec_with_cap [f] m )
    : ( Vec f ) v ( vec_with_cap [f] * m - to from )
    = j 0
    ~ < j m {
        ( vec_push [f] t ( vec_at [f] . k t j ) )
        : ~ i c from
        ~ < c to { ( vec_push [f] v ( vec_at [f] . k v + * 10 j c ) ) = c + c 1 }
        = j + j 1
    }
    ( vec_push [Motion] into @ Motion { node what @ Between { Linear } t v } )
}

// What moves a node whose place at a moment `at` gives, beside `rest`.
@ keys_of_node i node Trs rest ( Vec f ) times inout KeyRoom room ( Vec Motion ) into ( @ Trs f ) at → v {
    : Keys k ( keys_make times 10 T room \ f t → ( Vec f ) { ^ ( _trs_numbers ( at t ) ) } )
    : ( Vec f ) r ( _trs_numbers rest )
    ( __motion k 0 3 node @ Moves { Place } r into )
    ( __motion k 3 7 node @ Moves { Turn } r into )
    ( __motion k 7 10 node @ Moves { Size } r into )
}

// The weights of a node's morph targets, `n` of them at a moment.
@ keys_of_weights i node i n ( Vec f ) times inout KeyRoom room ( Vec Motion ) into ( @ ( Vec f ) f ) at → v {
    : Keys k ( keys_make times n F room at )
    ? == 0 ( vec_len [f] . k t ) { ^ } {}
    ( vec_push [Motion] into @ Motion { node @ Moves { Shape } @ Between { Linear } . k t . k v } )
}

// Can the transform be told by a move, a turn and a scale along the axes?
@ aff_has_no_shear Aff m → b {
    : f x ( v3_len . m x )
    : f y ( v3_len . m y )
    : f z ( v3_len . m z )
    ? | | == x 0.0 == y 0.0 == z 0.0 { ^ F } {}
    ^ & & < ( float_abs ( v3_dot . m x . m y ) ) * 1.0e-6 * x y < ( float_abs ( v3_dot . m y . m z ) ) * 1.0e-6 * y z < ( float_abs ( v3_dot . m z . m x ) ) * 1.0e-6 * z x
}

// The node placed by m: by move, turn and scale where they can tell it.
@ node_place inout SceneNode n Aff m → v {
    ? ( aff_has_no_shear m ) {
        : Trs r ( aff_split m )
        = . n t . r t
        = . n r . r r
        = . n s . r s
        = . n trs T
    } {
        // (what an animation changes, it changes from the nearest there is)
        : Trs r ( aff_split m )
        = . n t . r t
        = . n r . r r
        = . n s . r s
        = . n m m
        = . n trs F
    }
}
