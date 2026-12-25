// owner_given_away_below_a_defer_while_a_destructor_reads_it_is_refused: what is bound after a `;` is released before the chain runs, and that release asked nothing.
// map: §2.14 | A2 | rejected | - | AGORA-1814
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ eats sink String x → v {}

@ main → i {
    ; {}
    : ~ String x ( string_from `text of its own` )
    : W w ( view x )
    ( eats x )
    ^ 0
}
