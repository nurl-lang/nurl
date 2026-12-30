// (AGORA-2177) `told` reads a part of the value it takes over, and its drop flag stays as it is: nurlc
// writes that as `xor i1 %flag, false`.
$ `stdlib/core/string.nu`

: Note { String text i n }

@ told ? Note r → i {
    ^ ?? r {
        T x → + ( string_len . x text ) . x n
        F → 0
    }
}

@ main → i {
    ( nurl_println_int ( told @ ?Note { T @ Note { ( string_from `abc` ) 4 } } ) )
    ^ 0
}
