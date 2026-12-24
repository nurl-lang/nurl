$ `stdlib/std/arc.nu`

@ make → ( Arc i ) { ^ ( arc_new [i] 7 ) }

: ( Arc i ) g ( make )

@ e sink ( Arc i ) a → i { ^ ( arc_get [i] a ) }

@ main → i { ( nurl_print_int ( e g ) ) ( nurl_print_int ( e g ) ) ^ 0 }
