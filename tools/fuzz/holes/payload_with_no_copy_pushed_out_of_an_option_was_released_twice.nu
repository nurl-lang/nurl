// payload_with_no_copy_pushed_out_of_an_option_was_released_twice: `( vec_push [?B] v . o 1 )`, B with a destructor and no copy: the payload went into the Vec and stayed in o.
// map: §7.6 | A2 | runs-clean | - | AGORA-1501: a payload with no copy leaves its option for a callee that stores it, as for a `sink`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: B { ( Vec i ) v }

% Drop B { @ drop B b → v { ( nurl_println_int ( vec_len [i] . b v ) ) } }

@ mk → ?? B { ^ @ ?? B { T @ ?B { T @ B { ( vec_new [i] ) } } } }

@ main → i {
    : ?? B o ( mk )
    : ( Vec ? B ) v ( vec_new [? B] )
    ( vec_push [? B] v . o 1 )
    ^ 0
}
