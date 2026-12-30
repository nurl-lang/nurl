// tests/bowl.nu — bodies of five kinds dropped into a bowl: how long a step takes.
//
//   bowl <bodies> <threads> <steps>
$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `src/world.nu`

@ must ! i String r → i { ?? r { T h → { ^ h } F e → { ( nurl_println ( string_data e ) ) ^ -1 } } }

@ say s what f x → v { ( nurl_print what ) ( nurl_print ` ` ) ( nurl_println ( nurl_str_float x ) ) }

@ bowl Physics w → v {
    : i n 65 : ( Vec f ) h ( vec_new [f] ) : ~ i j 0
    ~ < j n { : ~ i k 0 ~ < k n { : f x - # f k 32.0 : f z - # f j 32.0 ( vec_push [f] h * 0.03 + * x x * z z ) = k + k 1 } = j + j 1 }
    : i g ( must ( phys_field w n n ( v2 1.0 1.0 ) h ) )
    : i b ( must ( phys_put w ( body_spec STATIC ( v3 -32.0 0.0 -32.0 ) ) ( solid_field g ) ( matter 1000.0 0.6 0.0 ) ) )
}

@ drop Physics w i n → v {
    : ( Vec V3 ) pts ( vec_new [V3] )
    : f g 1.618033988749895
    : ~ i s 0
    ~ < s 4 { : f a ? == & s 1 0 1.0 -1.0 : f b ? == & s 2 0 g - 0.0 g ( vec_push [V3] pts ( v3 0.0 * 0.25 a * 0.25 b ) ) ( vec_push [V3] pts ( v3 * 0.25 a * 0.25 b 0.0 ) ) ( vec_push [V3] pts ( v3 * 0.25 b 0.0 * 0.25 a ) ) = s + s 1 }
    : i hull ( must ( phys_hull w pts ) )
    : ~ i k 0
    ~ < k n {
        : i layer / k 400 : i r / % k 400 20 : i c % k 20
        : V3 p ( v3 + * 1.1 - # f c 9.5 * 0.0154 # f % * k 7919 13 + 8.0 * 1.1 # f layer + * 1.1 - # f r 9.5 * 0.0154 # f % * k 104729 13 )
        : ~ BodySpec sp ( body_spec DYNAMIC p )
        = . sp turn ( quat_about ( v3 1.0 # f % k 3 0.5 ) * 0.1 # f % k 31 )
        : i t % k 5
        : Solid fo ? == t 0 ( solid_box ( v3 0.4 0.3 0.35 ) ) ? == t 1 ( solid_ball 0.4 ) ? == t 2 ( solid_capsule 0.25 0.25 ) ? == t 3 ( solid_cylinder 0.35 0.35 ) ( solid_hull hull )
        : i _b ( must ( phys_put w sp fo ( matter 1000.0 0.5 0.0 ) ) )
        = k + k 1 }
}

@ main → i {
    : i n ( nurl_str_to_int ( nurl_argv_get 1 ) )
    : i threads ( nurl_str_to_int ( nurl_argv_get 2 ) )
    : i steps ( nurl_str_to_int ( nurl_argv_get 3 ) )
    : ~ PhysicsOpts o ( phys_opts ) = . o threads threads
    : ~ Physics w ( phys_new o )
    ( bowl w ) ( drop w n )
    : ~ i k 0 : ~ i worst 0 : ~ i sum 0 : ~ i block 0
    ~ < k steps {
        : i t0 ( monotonic_ns )
        ( phys_step w / 1.0 60.0 )
        : i t - ( monotonic_ns ) t0
        = sum + sum t = block + block t ? > t worst { = worst t } {}
        = k + k 1
        ? == 0 % k 60 { : PhysicsState s ( phys_state w )
            ( nurl_print ( nurl_str_int k ) ) ( nurl_print ` ms ` ) ( nurl_print ( nurl_str_float / # f / block 60000 1000.0 ) ) ( nurl_print ` worst ` ) ( nurl_print ( nurl_str_float / # f / worst 1000 1000.0 ) )
            ( nurl_print ` awake ` ) ( nurl_print ( nurl_str_int . s awake ) ) ( nurl_print ` pairs ` ) ( nurl_print ( nurl_str_int . s pairs ) ) ( nurl_print ` touching ` ) ( nurl_print ( nurl_str_int . s touching ) ) ( nurl_print ` points ` ) ( nurl_print ( nurl_str_int . s points ) )
            ( nurl_print ` parts ` ) ( nurl_print ( nurl_str_int . s parts ) ) ( nurl_print ` batches ` ) ( nurl_print ( nurl_str_int . s batches ) ) ( nurl_print ` colors ` ) ( nurl_print ( nurl_str_int . s colors ) ) ( nurl_print ` between ` ) ( nurl_println ( nurl_str_int . s between ) )
            = block 0 = worst 0 } {}
    }
    : PhysicsSums e ( phys_sums w )
    ( nurl_print `ms a step ` ) ( nurl_print ( nurl_str_float / # f / sum * steps 1000 1000.0 ) ) ( nurl_print ` kinetic ` ) ( nurl_print ( nurl_str_float . e kinetic ) ) ( nurl_print ` hash ` ) ( nurl_println ( nurl_str_int ( phys_hash w ) ) )
    ^ 0 }
