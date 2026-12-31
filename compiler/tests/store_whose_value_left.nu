// store_whose_value_left.nu — an assignment whose value is a `?` or a `??` with
// arms that all leave stores nothing. As the last statement of a block its dead
// store ended the block, and LLVM refused the module (AGORA-2194).
$ `stdlib/core/string.nu`

: P { i x }

@ variable i n → i {
    : ~ i z 0
    ~ < z 5 {
        = z + z 1
        = z ? > n 3 { ^ 10 } { break }
    }
    ^ z
}

@ field i n → i {
    : ~ P p @ P { 7 }
    ~ T { = . p x ? > n 3 { ^ 20 } { break } }
    ^ . p x
}

@ element i n → i {
    : ~ [i w [i | 1 2]
    : ~ i k 0
    ~ < k 2 {
        = k + k 1
        = . w 0 ? > n 3 { ^ 30 } { continue }
    }
    ^ + k . w 0
}

@ text ? i o → i {
    : ~ String st ( string_from `kept` )
    ~ T { = st ?? o { T v → { ^ v } F → { break } } }
    ^ ( string_len st )
}

@ main → i {
    ( nurl_println_int ( variable 9 ) )
    ( nurl_println_int ( variable 1 ) )
    ( nurl_println_int ( field 9 ) )
    ( nurl_println_int ( field 1 ) )
    ( nurl_println_int ( element 9 ) )
    ( nurl_println_int ( element 1 ) )
    ( nurl_println_int ( text @ ?i { T 40 } ) )
    ( nurl_println_int ( text @ ?i { F } ) )
    ^ 0
}
