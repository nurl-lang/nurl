// parameter_stored_in_a_locals_field_and_the_local_kept_by_a_container_runs_clean: a parameter is given to a field of a local struct, by its name, by a second name and on one path only, and the struct is then pushed, put back into an `Rc`, or given to an `inout` parameter.
// Guard for agora #1490: the field holds a copy of the parameter, so the container holds nothing of the caller's argument, which may end first.
// main c2d72a573: refused, "'v' holds a view of the value of the call to 'mk'": the field was taken for a lend of the parameter.
// map: §7.6 | A2 | runs-clean | - | agora #1490 guard: a parameter copied into a local's field, the local kept by a container
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Router { ( Vec String ) routes }
: Impl { Router router i n }

@ mk i n → Router {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from ( nurl_str_cat `a route long enough for the heap ` ( nurl_str_int n ) ) ) )
    ^ @ Router { v }
}

@ empty → Impl { ^ @ Impl { @ Router { ( vec_new [String] ) } 0 } }

@ by_name ( Vec Impl ) p Router r → v { : ~ Impl a ( empty ) = . a router r ( vec_push [Impl] p a ) }

@ by_second_name ( Vec Impl ) p Router r → v { : Router q r : ~ Impl a ( empty ) = . a router q ( vec_push [Impl] p a ) }

@ on_one_path ( Vec Impl ) p Router r b c → v { : ~ Impl a ( empty ) ? c { = . a router r } {} ( vec_push [Impl] p a ) }

@ into_an_rc ( Rc Impl ) h Router r → v {
    : ~ Impl a ( rc_take [Impl] h )
    = . a router r
    ( rc_restore [Impl] h a )
}

@ given_back inout Impl p Router r → v { : ~ Impl a ( empty ) = . a router r = p a }

@ first Impl a → s { ^ ? == ( vec_len [String] . . a router routes ) 0 `-` ( string_data ( vec_at [String] . . a router routes 0 ) ) }

@ main → i {
    : ( Vec Impl ) v ( vec_new [Impl] )
    ( by_name v ( mk 1 ) )
    { : Router mine ( mk 2 ) ( by_name v mine ) ( by_second_name v mine ) ( on_one_path v mine T ) ( on_one_path v mine F ) }
    ~ a v { ( nurl_println ( first a ) ) }
    : ( Rc Impl ) h ( rc_new [Impl] ( empty ) )
    ( into_an_rc h ( mk 3 ) )
    ( nurl_println ( first ( rc_get [Impl] h ) ) )
    : ~ Impl p ( empty )
    ( given_back p ( mk 4 ) )
    ( nurl_println ( first p ) )
    ^ 0
}
