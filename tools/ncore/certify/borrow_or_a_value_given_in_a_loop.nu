// A `: ~` name that starts as a borrow and is given a value of its own in a
// loop (AGORA-2233): in each round, in some rounds after a read of the one
// before, and by a join. The value it had goes where the next one comes.
$ `stdlib/core/string.nu`

@ each String t i n → i {
    : ~ String body t
    : ~ i k 0
    ~ < k n {
        = body ( string_from `abcd` )
        = k + k 1
    }
    ^ ( string_len body )
}

@ some String t i n → i {
    : ~ String body t
    : ~ i k 0
    ~ < k n {
        ? > ( string_len body ) 2 {
            : String next ( string_from `ab` )
            = body next
        } { ? > k 5 { break } {} }
        = k + k 1
    }
    ^ ( string_len body )
}

@ joined String t ? String o i n → i {
    : ~ String body t
    : ~ i k 0
    ~ < k n {
        = body ?? o { T x → x F → ( string_from `none` ) }
        = k + k 1
    }
    ^ ( string_len body )
}

@ main → i {
    : String s ( string_from `abc` )
    : ?String o @ ?String { T ( string_from `zz` ) }
    ^ - + ( each s 3 ) + ( some s 9 ) ( joined s o 2 ) 8
}
