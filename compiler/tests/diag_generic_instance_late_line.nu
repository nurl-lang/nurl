// diag_generic_instance_late_line.nu — an error inside a generic instance
// whose template sits far down its file is reported on the template's
// own line, with that line echoed (AGORA-1325: the instance is lexed as
// starting on that line, nurl_lex_new_at, not padded down to it).
$ `stdlib/core/string.nu`

@ filler1 i x → i { ^ + x 1 }

@ filler2 i x → i { ^ + x 2 }

@ filler3 i x → i { ^ + x 3 }

@ filler4 i x → i { ^ + x 4 }

@ filler5 i x → i { ^ + x 5 }

@ filler6 i x → i { ^ + x 6 }

@ filler7 i x → i { ^ + x 7 }

@ filler8 i x → i { ^ + x 8 }

@ filler9 i x → i { ^ + x 9 }

@ filler10 i x → i { ^ + x 10 }

@ filler11 i x → i { ^ + x 11 }

@ filler12 i x → i { ^ + x 12 }

@ filler13 i x → i { ^ + x 13 }

@ filler14 i x → i { ^ + x 14 }

@ filler15 i x → i { ^ + x 15 }

@ filler16 i x → i { ^ + x 16 }

@ filler17 i x → i { ^ + x 17 }

@ filler18 i x → i { ^ + x 18 }

@ filler19 i x → i { ^ + x 19 }

@ filler20 i x → i { ^ + x 20 }

@ filler21 i x → i { ^ + x 21 }

@ filler22 i x → i { ^ + x 22 }

@ filler23 i x → i { ^ + x 23 }

@ filler24 i x → i { ^ + x 24 }

@ filler25 i x → i { ^ + x 25 }

@ filler26 i x → i { ^ + x 26 }

@ filler27 i x → i { ^ + x 27 }

@ filler28 i x → i { ^ + x 28 }

@ filler29 i x → i { ^ + x 29 }

@ filler30 i x → i { ^ + x 30 }

@ filler31 i x → i { ^ + x 31 }

@ filler32 i x → i { ^ + x 32 }

@ filler33 i x → i { ^ + x 33 }

@ filler34 i x → i { ^ + x 34 }

@ filler35 i x → i { ^ + x 35 }

@ filler36 i x → i { ^ + x 36 }

@ filler37 i x → i { ^ + x 37 }

@ filler38 i x → i { ^ + x 38 }

@ filler39 i x → i { ^ + x 39 }

@ filler40 i x → i { ^ + x 40 }

@ measure [T] T x → i {
    : i base 1
    ^ + base ( string_len x )
}

@ main → i {
    ^ ( measure [i] 7 )
}
