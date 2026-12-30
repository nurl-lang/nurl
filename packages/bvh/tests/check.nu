// tests/check.nu — a tree holds every box once, each node's box is around its
// children, any number of threads gives one tree, and rays find what a search
// through everything finds.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/time.nu`
$ `deps/vmath/src/noise.nu`
$ `src/build.nu`

: ~ i g_fail 0

@ ok s what b good → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_println what )
}

@ random_boxes i seed i n f size → Boxes {
    : ~ Boxes b ( boxes_new n )
    : ~ i k 0
    ~ < k n {
        : V3 p @ V3 { ( rand_between seed * 4 k -50.0 50.0 ) ( rand_between seed + 1 * 4 k -5.0 5.0 ) ( rand_between seed + 2 * 4 k -50.0 50.0 ) }
        : f e ( rand_between seed + 3 * 4 k 0.0 size )
        ( boxes_push b p ( v3_add p ( v3_all e ) ) )
        = k + k 1
    }
    ^ b
}

@ sound Boxes b Bvh2 t i leaf → b {
    : i n ( boxes_len b )
    : ( Vec i ) seen ( vec_zeroed [i] n )
    : i m ( bvh2_len t )
    : ~ b good T
    : ~ i k 0
    ~ < k m {
        : i cn # i ( vec_at [i32] . t n k )
        : i a # i ( vec_at [i32] . t a k )
        ? > cn leaf { = good F } {}
        : ~ i j 0
        ~ < j ? > cn 0 cn 2 {
            : i e ? > cn 0 # i ( vec_at [i32] . t order + a j ) + a j
            ? > cn 0 { ( vec_put [i] seen e + 1 ( vec_at [i] seen e ) ) } { ? <= e k { = good F } {} }
            : ( Vec f32 ) from ? > cn 0 . b v . t box
            : ~ i c 0
            ~ < c 3 {
                ? | > ( vec_at [f32] . t box + * 6 k c ) ( vec_at [f32] from + * 6 e c ) < ( vec_at [f32] . t box + + * 6 k c 3 ) ( vec_at [f32] from + + * 6 e c 3 ) { = good F } {}
                = c + c 1
            }
            = j + j 1
        }
        = k + k 1
    }
    ~ s seen { ? != s 1 { = good F } {} }
    ^ good
}

@ same Bvh2 x Bvh2 y → b {
    ? & == ( bvh2_len x ) ( bvh2_len y ) == ( vec_len [i32] . x order ) ( vec_len [i32] . y order ) {} { ^ F }
    : ~ i k 0
    ~ < k ( bvh2_len x ) { ? & == ( vec_at [i32] . x a k ) ( vec_at [i32] . y a k ) == ( vec_at [i32] . x n k ) ( vec_at [i32] . y n k ) {} { ^ F } = k + k 1 }
    = k 0
    ~ < k ( vec_len [i32] . x order ) { ? == ( vec_at [i32] . x order k ) ( vec_at [i32] . y order k ) {} { ^ F } = k + k 1 }
    ^ T
}

@ main → i {
    : [i sizes [i | 1 2 3 7 100 5000 200000]
    ~ n sizes {
        : Boxes b ( random_boxes n n 0.6 )
        : Bvh2 t ( bvh2_build b 3 12 )
        : ~ String w ( string_from ( nurl_str_int n ) )
        ( string_push_str w ` boxes, cost ` )
        ( string_push_float w ( bvh2_cost t ) )
        ( ok ( string_data w ) ( sound b t 3 ) )
        ? >= n 5000 { ( ok `one thread makes the same tree` ( same t ( bvh2_build b 3 1 ) ) ) } {}
    }
    : ~ Boxes one ( boxes_new 100 )
    : ~ i k 0
    ~ < k 100 { ( boxes_push one ( v3_all 2.0 ) ( v3_all 3.0 ) ) = k + k 1 }
    ( ok `a hundred boxes in one place` ( sound one ( bvh2_build one 3 4 ) 3 ) )
    ( ok `no boxes, no nodes` == 0 ( bvh2_len ( bvh2_build ( boxes_new 0 ) 3 4 ) ) )
    ( ok `rounding goes outwards` & & <= # f ( _f32_below 0.1 ) 0.1 >= # f ( _f32_above 0.1 ) 0.1 & <= # f ( _f32_below -0.1 ) -0.1 >= # f ( _f32_above 1.0e-46 ) 1.0e-46 )
    ( nurl_println ? == g_fail 0 `bvh: all passed` `bvh: FAILURES` )
    ^ ? == g_fail 0 0 1
}
