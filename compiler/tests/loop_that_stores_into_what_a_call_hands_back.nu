// A loop that stores into what a call hands back, `= . ( mk ) 0 9`, beside one that stores
// into a field of a binding: the store names no binding to keep a flag for (AGORA-1925).
$ `stdlib/core/string.nu`

: W { String s i n }

@ mk → [i { ^ [i | 7 8] }

@ main → i {
    : ~ W w @ W { ( string_from `x` ) 0 }
    : ~ i k 0
    ~ < k 3 { = . ( mk ) 0 9 = . w s ( string_from ( nurl_str_int k ) ) = k + k 1 }
    ~ < k 5 { = . ( mk ) 1 9 = k + k 1 }
    ( nurl_println ( string_data . w s ) )
    ( nurl_println_int k )
    ^ 0
}
