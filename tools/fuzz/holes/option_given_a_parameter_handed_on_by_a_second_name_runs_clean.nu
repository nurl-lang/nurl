// option_given_a_parameter_handed_on_by_a_second_name_runs_clean: `= v a  : ?String z v  ( eat z )` hands on a, a parameter the function reads afterwards.
// Guard for AGORA-1896: the option released the parameter's value under its owner, heap-use-after-free.
// map: §7.6 | A2 | runs-clean | - | an option given a borrowed parameter by = and handed on by a second name: what is given away is a value of its own
$ `stdlib/core/string.nu`

@ mk → ?String { ^ @ ?String { T ( string_from `a text long enough for the heap` ) } }

@ read ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ eat sink ? String x → i { ^ ( read x ) }

@ f ? String a → i {
    : ~ ? String v ( mk )
    = v a
    : ?String z v
    ^ + ( eat z ) ( read a )
}

@ main → i {
    : ?String o ( mk )
    ^ - ( f o ) 62
}
