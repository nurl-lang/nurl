// owner_given_a_new_value_in_a_defers_body_while_a_destructor_reads_it_is_refused: a defer's own bindings are released after the chain, and nurlc's engine asked nothing there either.
// map: §2.14 | A2 | rejected | - | AGORA-1814
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ main → i {
    ; {
        : ~ String x ( string_from `text of its own` )
        : W w ( view x )
        = x ( string_from `another` )
    }
    ^ 0
}
