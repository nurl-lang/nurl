// binding_of_a_calls_whole_lend_pushed_leaves_its_owner: `: String a ( same o )  ( vec_push v a )`
// The Vec is given a copy and o keeps its own value, which o then released to no one: it leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1521: the owner was taken for moved where a copy was pushed
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ same String x → String { ^ x }

@ once → i {
    : String o ( string_from `a text long enough for the heap` )
    : String a ( same o )
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v a )
    ^ + ( string_len o ) ( vec_len [String] v )
}

@ twice b c → i {
    : ~ String o ( string_from `a text long enough for the heap` )
    : ~ String a ( same o )
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v a )
    ? c { = a ( string_from `another text long enough for it` ) } {}
    ( vec_push [String] v a )
    ^ + ( string_len o ) ( vec_len [String] v )
}

@ main → i { ( nurl_println_int + ( once ) + ( twice T ) ( twice F ) ) ^ 0 }
