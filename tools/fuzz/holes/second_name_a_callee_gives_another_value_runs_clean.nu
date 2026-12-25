// second_name_a_callee_gives_another_value_runs_clean: a `: ~` name of a value that
// cannot be copied, handed `inout` to a function that gives it another value,
// owns the value from there; handed to one that only reads it, it stays a borrow.
// map: §2.4 | A2 | runs-clean | - | such a name owned the value from its first line on (AGORA-1579)
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | E { Has H None }

@ mk i n → H { ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ num H h → i { ^ + . h n ( string_len . h t ) }

@ see E e → i { ^ ?? e { Has h → ( num h ) None → 0 } }

@ look inout H h → i { ^ ( num h ) }

@ renew inout H h → v { = h ( mk 50 ) }

@ through inout H h i depth → v { ? > depth 0 { ( through h - depth 1 ) } { ( renew h ) } }

@ field inout H h → v { = . h t ( string_from `another text that is on the heap` ) }

@ clear inout E e → v { = e @ E { None } }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ only_read → v {
    : H a ( mk 1 )
    { : ~ H y a ( check == ( look y ) 40 `a name that is read` ) }
    ( check == ( num a ) 40 `the source, after its name ended` )
}

@ renewed b c → v {
    : H a ( mk 2 )
    : ~ H y a
    ? c { ( renew y ) } {}
    ( check == ( num y ) ? c 89 41 `a name given another value on some runs` )
}

@ renewed_deeper sink H p → i {
    : ~ H y p
    ( through y 2 )
    ( field y )
    ^ ( num y )
}

@ in_a_loop → v {
    : H a ( mk 3 )
    : ~ H y a
    : ~ i k 0
    ~ < k 3 { ( renew y ) = k + k 1 }
    ( check == ( num y ) 89 `a name given another value in a loop` )
}

@ an_enum sink E p → i {
    : ~ E y p
    ( clear y )
    ^ ( see y )
}

@ main → i {
    ( only_read )
    ( renewed T )
    ( renewed F )
    ( check == ( renewed_deeper ( mk 4 ) ) 82 `a parameter's name` )
    ( in_a_loop )
    ( check == ( an_enum @ E { Has ( mk 5 ) } ) 0 `an enum's name` )
    ^ 0
}
