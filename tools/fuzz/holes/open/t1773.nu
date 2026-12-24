$ `stdlib/std/arc.nu`

@ make → ( Arc i ) { ^ ( arc_new [i] 7 ) }

: ( Arc i ) g ( make )

@ r → ( Arc i ) { ^ g }

@ one → i { : ( Arc i ) a ( r ) ^ ( arc_get [i] a ) }

@ main → i { ( nurl_print_int ( one ) ) ( nurl_print_int ( one ) ) ^ 0 }
