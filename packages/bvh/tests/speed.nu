// tests/speed.nu [n] [threads] — how long a tree takes.
$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/args.nu`
$ `deps/vmath/src/noise.nu`
$ `src/build.nu`

@ main → i {
    : i n ? > ( nurl_argv_count ) 1 ( nurl_str_to_int ( nurl_argv_get 1 ) ) 1000000
    : i nt ? > ( nurl_argv_count ) 2 ( nurl_str_to_int ( nurl_argv_get 2 ) ) 12
    : ~ Boxes b ( boxes_new n )
    : ~ i k 0
    ~ < k n {
        : V3 p @ V3 { ( rand_between 1 * 4 k -50.0 50.0 ) ( rand_between 1 + 1 * 4 k -5.0 5.0 ) ( rand_between 1 + 2 * 4 k -50.0 50.0 ) }
        ( boxes_push b p ( v3_add p ( v3_all 0.1 ) ) )
        = k + k 1
    }
    : i t0 ( monotonic_ns )
    : Bvh2 t ( bvh2_build b 3 nt )
    : i t1 ( monotonic_ns )
    ( nurl_print ( nurl_str_int / - t1 t0 1000000 ) ) ( nurl_print ` ms, cost ` ) ( nurl_println ( nurl_str_float ( bvh2_cost t ) ) )
    ^ 0
}
