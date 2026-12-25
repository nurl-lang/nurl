// `( Vec !i Held )`, Held with a destructor and no copy: refused with the way
// to write it, a struct around the result (AGORA-1517).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Held { String s }

% Drop Held { @ drop Held h → v { ( nurl_println_int ( string_len . h s ) ) } }

@ held i n → !i Held { ^ @ !i Held { F @ Held { ( string_from `text` ) } } }

@ main → i {
    : ( Vec ! i Held ) v ( vec_new [! i Held] )
    ( vec_push [! i Held] v ( held 1 ) )
    ^ ( vec_len [! i Held] v )
}
