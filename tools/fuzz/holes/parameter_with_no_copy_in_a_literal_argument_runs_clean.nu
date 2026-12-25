// parameter_with_no_copy_in_a_literal_argument_runs_clean: `( look @ W { p 1 } )`, p an `in` parameter with a `% Drop`: p goes where the callee's argument goes, and where the callee only reads that, its caller keeps it. It was released by nobody.
// The value is released once, whether the callee reads the literal, takes it, hands it back or keeps it, in an enum and a nested literal, and whether the caller gives a temporary or a name.
// map: §7.6 | A2 | runs-clean | - | AGORA-1831
$ `stdlib/core/string.nu`

: D { String v i t }

: W { D c i k }

: N { W w i z }

: | U { One D i None }

% Drop D { @ drop D x → v { ( nurl_print `d` ) } }

@ mk → D { ^ @ D { ( string_from `a text long enough to be on the heap` ) 1 } }

@ look W w → i { ^ ( string_len . . w c v ) }

@ take sink W w → i { ^ . . w c t }

@ same W w → W { ^ w }

@ keep W w → N { ^ @ N { w 3 } }

@ var U u → i { ^ ?? u { One x k → + . x t k None → 0 } }

@ nest N n → i { ^ . . . n w c t }

@ a1 D p → i { ^ ( look @ W { p 1 } ) }

@ a2 D p → i { ^ ( take @ W { p 1 } ) }

@ a3 D p → i { : W w ( same @ W { p 1 } ) ^ . w k }

@ a4 D p → i { : N n ( keep @ W { p 1 } ) ^ . n z }

@ a5 D p → i { ^ ( var @ U { One p 2 } ) }

@ a6 D p → i { ^ ( nest @ N { @ W { p 1 } 2 } ) }

@ kept → i {
    : D d ( mk )
    ( nurl_println_int ( a1 d ) )
    ( nurl_println_int ( a3 d ) )
    ( nurl_println_int ( a5 d ) )
    ( nurl_println_int ( a6 d ) )
    ^ . d t
}

@ main → i {
    ( nurl_println_int ( kept ) )
    ( nurl_println_int ( a1 ( mk ) ) )
    ( nurl_println_int ( a2 ( mk ) ) )
    ( nurl_println_int ( a3 ( mk ) ) )
    ( nurl_println_int ( a4 ( mk ) ) )
    ( nurl_println_int ( a5 ( mk ) ) )
    ( nurl_println_int ( a6 ( mk ) ) )
    ^ 0
}
