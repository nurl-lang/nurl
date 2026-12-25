// field_of_a_parameter_given_away_through_a_name: `: ~ ( Vec i ) z . w f  ( eat z )`, w a `sink` parameter: the field is gone, whatever name it went by
// main ec5b67431: accepted, and the field read after it was empty (100 for 101).
// map: §2.12 | A1 | rejected | - | AGORA-1724: a field of a parameter given away through a name of it, and read again
$ `stdlib/core/vec.nu`

: W { ( Vec i ) f i n }

@ mk → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 7 ) ^ v }

@ eat sink ( Vec i ) x → i { ^ ( vec_len [i] x ) }

@ f sink W w → i { : ~ ( Vec i ) z . w f : i r ( eat z ) ^ + * 100 r ( vec_len [i] . w f ) }

@ main → i { ( nurl_println_int ( f @ W { ( mk ) 1 } ) ) ^ 0 }
