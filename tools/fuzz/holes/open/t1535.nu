$ `stdlib/core/string.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_println_int ( nurl_str_len . t v ) ) } }

: L { String buf Tk t }

@ mkl → L {
    : String b ( string_from `a text long enough for the heap` )
    : Tk t @ Tk { ( string_data b ) 1 }
    ^ @ L { b t }
}

@ main → i { : L l ( mkl ) ^ - . . l t n 1 }
