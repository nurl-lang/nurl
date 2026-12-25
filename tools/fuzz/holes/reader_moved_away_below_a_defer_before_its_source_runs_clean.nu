// reader_moved_away_below_a_defer_before_its_source_runs_clean: guard: moved out first, on every path or on some, the reader reads what is there.
// map: §2.14 | A2 | runs-clean | - | AGORA-1814 guard
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ eatw sink W w → v {}

@ eats sink String x → v {}

@ f → v { ; {} : ~ String x ( string_from `text of its own` ) : W w ( view x ) ( eatw w ) ( eats x ) }

@ g b c → v { : ~ String x ( string_from `text of its own` ) ; { = x ( string_from `other` ) } : W w ( view x ) ? c { ( eatw w ) } {} }

@ main → i { ( f ) ( g F ) ( g T ) ^ 0 }
