// AGORA-2038: a closure that gives a binding it captures by name a new value,
// called more than once: twice in a row, in a loop, with an argument and an
// answer, beside captures its environment holds, through a second binding,
// beside a function and a field named like its variable in the core IR (`v4`).
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ txt i k → String {
    : String s ( string_from `text ` )
    ( string_push_int s k )
    ^ s
}

@ twice i k → i {
    : ~ String out ( string_from `own` )
    : ( @ v ) f \ → v { = out ( txt k ) }
    ( f )
    ( f )
    ^ ( string_len out )
}

@ looped i n → i {
    : ~ String out ( string_new )
    : ( @ i i ) f \ i k → i { = out ( txt k ) ^ ( string_len out ) }
    : ~ i sum 0
    : ~ i j 0
    ~ < j n {
        = sum + sum ( f j )
        = j + j 1
    }
    ^ + sum ( string_len out )
}

@ beside i k → i {
    : ~ String out ( string_new )
    : ~ ( Vec i ) seen ( vec_new [i] )
    : i a + k 1
    : i b * k 2
    : ( @ v i ) f \ i x → v {
        = out ( txt + a x )
        ( vec_push [i] seen + b x )
    }
    ( f 1 )
    ? > k 0 { ( f 2 ) } {}
    ^ + ( string_len out ) ( vec_len [i] seen )
}

: R { i a i v4 }

@ v4 i x → i { ^ + x 1 }

@ named R r → i {
    : ~ String out ( string_new )
    : ( @ v ) f \ → v { = out ( txt 1 ) }
    ( f )
    : i n ( v4 1 )
    : i m . r v4
    ( f )
    ^ + + n m ( string_len out )
}

@ main → i {
    ( nurl_println_int ( twice 7 ) )
    ( nurl_println_int ( looped 12 ) )
    ( nurl_println_int ( beside 3 ) )
    ( nurl_println_int ( named @ R { 0 0 } ) )
    ^ 0
}
