// The same as diag_closure_ret_uncopyable_call with a result type of two
// words, `!Res Err`: the report was parked as words, and the second word of
// the type became part of the file's name, so the compiler ended with
// `cannot open 'Err …'` and no error (AGORA-1671).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Res { ( Vec i ) buf }

% Drop Res {
    @ drop Res r → v { ( vec_free [i] . r buf ) }
}

: Err { String why }

: Holder { ! Res Err made }

@ peek Holder h → !Res Err { ^ . h made }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    : Holder h @ Holder { @ !Res Err { T @ Res { v } } }
    : ( @ !Res Err ) f \ → !Res Err { ( peek h ) }
    ?? ( f ) { T a → { ( nurl_println_int ( vec_len [i] . a buf ) ) } F _ → {} }
    ^ 0
}
