// arm_value_that_reads_a_binding_of_the_arm_is_its_own_runs_clean: an arm whose value reads a
// binding the arm made - a field of it, a call's lend of it, one arm of a join
// that names it - hands on a value of its own: the binding ends with the arm.
// map: §7.6 | A3 | runs-clean | - | a lend of an arm's own binding is copied where the arm ends
$ `stdlib/core/string.nu`

: Tag { String name i id }

@ show String a → i { ^ ( string_len a ) }

@ tag s x → Tag { ^ @ Tag { ( string_from x ) 1 } }

@ first String a String b → String { ? > ( string_len a ) 0 { ^ a } {} ^ b }

@ field b c → i {
    : String y ( string_from `the outer y` )
    : String keep ? c { : Tag t ( tag `field` ) . t name } y
    ^ ( show keep )
}

@ call b c → i {
    : String y ( string_from `the outer y` )
    ^ ( show ? c { : String z ( string_from `z` ) ( first z y ) } y )
}

@ named_first b c → i {
    : String y ( string_from `the outer y` )
    ^ ( show ? c { : Tag t ( tag `field` ) : String w . t name w } y )
}

@ inner_join b c b d → i {
    : String x ( string_from `outer x` )
    : String y ( string_from `the outer y` )
    : String keep ? c { : String z ( string_from `z` ) ? d z x } y
    ^ ( show keep )
}

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: the value differs from the binding it reads: ` ) ( nurl_eprintln what ) } {}
}

@ main → i {
    ( want ( field T ) 5 `a field` )
    ( want ( field F ) 11 `the arm beside the field` )
    ( want ( call T ) 1 `a call` )
    ( want ( call F ) 11 `the arm beside the call` )
    ( want ( named_first T ) 5 `a name of a field` )
    ( want ( named_first F ) 11 `the arm beside the name` )
    ( want ( inner_join T T ) 1 `a join of the arm's binding` )
    ( want ( inner_join T F ) 7 `a join of an outer one` )
    ( want ( inner_join F T ) 11 `the arm beside the join` )
    ^ 0
}
