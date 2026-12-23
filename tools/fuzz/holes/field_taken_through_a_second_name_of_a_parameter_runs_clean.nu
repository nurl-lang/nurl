// field_taken_through_a_second_name_of_a_parameter_runs_clean: 'c' is a second name of
// the parameter 'p'. The field a 'sink' takes through it leaves 'p' as well, and what
// 'c' is given in its place is 'c''s.
// map: §2.1 | A3 | runs-clean | - | a field taken out of a parameter through a ': ~' name of it is emptied in the parameter too, and the name reads what it is given there next (AGORA-1504)
$ `stdlib/core/string.nu`

: W { String a String b i n }

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ mk → W { ^ @ W { ( text ) ( text ) 1 } }

@ eat sink String x → v {}

@ want W m s what → v {
    ? != + ( string_len . m a ) ( string_len . m b ) 60 { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ taken W p b k → v {
    : ~ W c p
    ( eat . c a )
}

@ taken_of_its_own sink W p b k → v {
    : ~ W c p
    ( eat . c a )
}

@ taken_and_given W p b k → v {
    : ~ W c p
    ( eat . c a )
    = . c a ( text )
    ( want c `taken_and_given` )
}

@ taken_and_given_of_its_own sink W p b k → v {
    : ~ W c p
    ( eat . c a )
    = . c a ( text )
    ( want c `taken_and_given` )
}

@ on_a_path W p b k → v {
    : ~ W c p
    ? k {
        ( eat . c a )
        = . c a ( text )
    } {}
    ( want c `on_a_path` )
}

@ on_a_path_of_its_own sink W p b k → v {
    : ~ W c p
    ? k {
        ( eat . c a )
        = . c a ( text )
    } {}
    ( want c `on_a_path` )
}

@ both_fields W p b k → v {
    : ~ W c p
    ( eat . c a )
    ( eat . c b )
    = . c a ( text )
    = . c b ( text )
    ( want c `both_fields` )
}

@ both_fields_of_its_own sink W p b k → v {
    : ~ W c p
    ( eat . c a )
    ( eat . c b )
    = . c a ( text )
    = . c b ( text )
    ( want c `both_fields` )
}

@ given_back sink W p b k → W {
    : ~ W c p
    ? k {
        ( eat . c a )
        = . c a ( text )
    } {}
    ^ c
}

@ all b k → v {
    ( taken ( mk ) k )
    ( taken_of_its_own ( mk ) k )
    ( taken_and_given ( mk ) k )
    ( taken_and_given_of_its_own ( mk ) k )
    ( on_a_path ( mk ) k )
    ( on_a_path_of_its_own ( mk ) k )
    ( both_fields ( mk ) k )
    ( both_fields_of_its_own ( mk ) k )
    ( want ( given_back ( mk ) k ) `given_back` )
}

@ main → i {
    ( all T )
    ( all F )
    ^ 0
}
