// option_with_no_copy_lent_out_of_a_local_on_some_runs_assigned_then_put_into_a_literal_runs_clean: `: ?K b ( pick c a )  = w b  : B y @ B { w 1 }`, `pick` handing back the local `a` or an option of its own, K with a `% Drop`: a's value goes over with `w` on the first run.
// Read under both names, and with `a` given another value before the literal is read. Refused by the first form of the rule for what is lent on some runs (AGORA-1774).
// map: §7.6 | A2 | runs-clean | - | AGORA-1828: a valid program that stays accepted
$ `stdlib/core/string.nu`

: K { i n String t }

: B { ? K k i z }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → ?K { ^ @ ?K { T @ K { n ( string_from `a text long enough for the heap` ) } } }

@ pick b c ? K x → ?K {
    ? c { ^ x } {}
    ^ ( mk 2 )
}

@ len ? K o → i { ^ ?? o { T e → + . e n ( string_len . e t ) F → 0 } }

@ plain b c → i {
    : ?K a ( mk 1 )
    : ?K b ( pick c a )
    : ~ ? K w ( mk 9 )
    = w b
    : B y @ B { w 1 }
    ^ + ( len . y k ) ( len a )
}

@ given_again b c → i {
    : ~ ? K a ( mk 1 )
    : ?K b ( pick c a )
    : ~ ? K w ( mk 9 )
    = w b
    : B y @ B { w 1 }
    = a ( mk 3 )
    ^ + ( len . y k ) ( len a )
}

@ main → i {
    ( nurl_println_int ( plain T ) )
    ( nurl_println_int ( plain F ) )
    ( nurl_println_int ( given_again T ) )
    ( nurl_println_int ( given_again F ) )
    ^ 0
}
