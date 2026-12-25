// field_of_a_sink_parameter_alone_in_a_returned_literal_runs_clean: `@ f sink W w → ?String { ^ @ ?String { T . w f } }`. The field was taken out of `w`, and `w` was held for handed back with it: nobody released its other fields (in v0.105.0 too; it refused `??String`).
// Closed: a field that goes into a returned literal leaves the rest of a `sink` parameter to be dropped, as it does a local's.
// AGORA-1897. LSan: 56 bytes leaked.
// map: §7.6 | B | runs-clean | - | a field of a `sink` struct as the last value of a returned literal: the struct's other fields were released by nobody
$ `stdlib/core/string.nu`

: W { String f String g i n }

: V { ? String f String g i n }

: R { i n String a }

: | E { One String i Two }

@ tx → String { ^ ( string_from `a text long enough for the heap` ) }

@ mw → W { ^ @ W { ( tx ) ( tx ) 3 } }

@ mv → V { ^ @ V { @ ?String { T ( tx ) } ( tx ) 3 } }

@ o sink W w → ?String { ^ @ ?String { T . w f } }

@ oo sink V w → ?? String { ^ @ ?? String { T . w f } }

@ r sink V w → !?String i { ^ @ !?String i { T . w f } }

@ s sink W w → R { ^ @ R { 1 . w g } }

@ e sink W w → E { ^ @ E { One . w g . w n } }

// Taken over on one way out, and only read on the other.
@ q b c sink W w → ?String { ? c { ^ @ ?String { T . w f } } {} ^ @ ?String { F } }

@ len ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ failed s what i r → i { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) ^ r }

@ main → i {
    : ~ i n + ( len ( o ( mw ) ) ) + ( len ( q T ( mw ) ) ) ( len ( q F ( mw ) ) )
    ?? ( oo ( mv ) ) { T x → { = n + n ( len x ) } F → {} }
    ?? ( r ( mv ) ) { T x → { = n + n ( len x ) } F x → {} }
    : R y ( s ( mw ) )
    = n + n ( string_len . y a )
    ?? ( e ( mw ) ) { One t k → { = n + n ( string_len t ) } Two → {} }
    ? != n 186 { ^ ( failed `the texts handed back` 1 ) } {}
    ^ 0
}
