// payload_of_an_option_of_a_result_keeps_its_own_type_runs_clean: the payload of an option of a
// result is the result, not what the result holds: bound by `??`, given to a
// join, compared again with `??`.
// map: §7.6 | A3 | runs-clean | - | the payload of `?!T E` is a `!T E`: the inner constructor's record does not name the outer's payload
$ `stdlib/core/string.nu`

@ make i n → ?!String i {
    ? == n 0 { ^ @ ?!String i { F } } {}
    ? == n 1 { ^ @ ?!String i { T @ !String i { F 7 } } } {}
    ^ @ ?!String i { T @ !String i { T ( string_from `made` ) } }
}

@ f i n → i {
    : ?!String i o ( make n )
    : !String i r ?? o { T h → h F → @ !String i { F 1 } }
    ?? r { T w → { ^ ( string_len w ) } F e → { ^ e } }
}

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: the payload is not the result it was made of: ` ) ( nurl_eprintln what ) } {}
}

@ main → i {
    ( want ( f 0 ) 1 `none` )
    ( want ( f 1 ) 7 `an error` )
    ( want ( f 2 ) 4 `a value` )
    ^ 0
}
