// call_result_with_a_view_handed_on.nu — a call's result that owns something
// and holds an `s` too, given at once to a call that may hand it back: released
// after the call where that one's result is its own, moved into the result where
// it is this one. (AGORA-1695)

$ `stdlib/core/string.nu`

: Held { String name s word }

@ open s word → Held { ^ @ Held { ( string_from `a name with some length to it` ) word } }

@ asked Held h b keep → !Held i {
    ? ! keep { ^ @ !Held i { F 1 } } {}
    ^ @ !Held i { T h }
}

@ outer s word b keep → !Held i { ^ ( asked ( open word ) keep ) }

@ main → i {
    ?? ( outer `w` F ) { T _ → {} F e → { ( nurl_println_int e ) } }
    ?? ( outer `word` T ) { T h → { ( nurl_print ( string_data . h name ) ) ( nurl_println . h word ) } F e → { ( nurl_println_int e ) } }
    ^ 0
}
