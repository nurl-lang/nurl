// second_name_of_a_borrowing_name_read_after_the_owner_changed_runs_clean: `: String b { a }  : String z b  = a ( mk 33 )`, `z` read after: the old value goes to `b`, which nothing reads, for `z`, which borrows through it.
// …and through a lending call of a field, whose old value a field store hands on.
// map: §7.6 | A2 | runs-clean | - | AGORA-1670
$ `stdlib/core/string.nu`

: Bx { String f i k }

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ id String x → String { ^ x }

@ of_a_local → i {
    : ~ String a ( mk 1 )
    : String b { a }
    : String z b
    = a ( mk 33 )
    ^ + * 100 ( string_len z ) ( string_len a )
}

@ of_a_field → i {
    : ~ Bx w @ Bx { ( mk 1 ) 1 }
    : String b ( id . w f )
    : String z b
    = . w f ( mk 33 )
    ^ + * 100 ( string_len z ) ( string_len . w f )
}

@ main → i {
    ? | != ( of_a_local ) 3334 != ( of_a_field ) 3334 { ( nurl_eprintln `probe check failed: a text is not what it was` ) } {}
    ^ 0
}
