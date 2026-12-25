// enum_a_join_took_from_its_owner_handed_to_a_sink_and_the_owner_given_another: `: ~ G a … : G j ? c a b  ( eat j )  = a ( mk 3 )`, G an enum whose payload has a `% Drop`: the slot of `j` was emptied for `eat` and its drop flag left up, so `= a` took the value for given back to `a` and released it a second time.
// Handed over by an `=` of its owner, of the other arm's, in a loop, and pushed.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: a value handed on takes the drop flag of what held it along
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: | G { Full H Bare i }

@ mk i n → G { ^ @ G { Full @ H { n ( string_from `a text long enough for the heap` ) } } }

@ eat sink G x → v { ( nurl_println_int ?? x { Full q → . q n Bare q → q } ) }

@ given b c → v {
    : ~ G a ( mk 1 )
    : ~ G b ( mk 2 )
    : G j ? c a b
    ( eat j )
    = a ( mk 3 )
    = b ( mk 4 )
}

@ in_a_loop → v {
    : ~ G a ( mk 1 )
    : ~ i k 0
    ~ < k 3 {
        : G j ? == k 1 ( mk 10 ) a
        ( eat j )
        = a ( mk + 20 k )
        = k + k 1
    }
}

@ pushed b c → v {
    : ( Vec G ) v ( vec_new [G] )
    : ~ G a ( mk 1 )
    : G j ? c a ( mk 2 )
    ( vec_push [G] v j )
    = a ( mk 3 )
    ( nurl_println_int ( vec_len [G] v ) )
}

@ main → i {
    ( given T )
    ( given F )
    ( in_a_loop )
    ( pushed T )
    ( pushed F )
    ^ 0
}
