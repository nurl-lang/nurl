// value_block_ending_in_a_field_assigned_past_its_struct: `= q { : B w ( mkb ) . w f }`, `= q { . w f }`, w of a scope that ends before q's, and one that lives on
// The block is the read it ends in, as it is to a `:` binding: the field moves out of a struct that ends first, and is borrowed where it lives on. q kept a borrow of what w released; over options both released it.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: heap-use-after-free
$ `stdlib/core/string.nu`

: B { String s ? String o }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mk → B { ^ @ B { ( txt ) @ ?String { T ( txt ) } } }

@ len ? String o → i { ?? o { T s → { ^ ( string_len s ) } F → { ^ 0 } } }

@ ends_first b c → i {
    : ~ String s ( txt )
    : ~ ? String o @ ?String { T ( txt ) }
    ? c {
        : B w ( mk )
        = s { . w s }
        = o { . w o }
    } {}
    : ~ i k 0
    ~ < k 2 {
        = s { : B v ( mk ) . v s }
        = o { : B u ( mk ) . u o }
        = k + k 1
    }
    ^ + ( string_len s ) ( len o )
}

@ lives_on → i {
    : B w ( mk )
    : ~ String s ( txt )
    : ~ ? String o @ ?String { T ( txt ) }
    = s { . w s }
    = o { . w o }
    ^ + + ( string_len s ) ( len o ) + ( string_len . w s ) ( len . w o )
}

@ main → i { ( nurl_println_int + + ( ends_first T ) ( ends_first F ) ( lives_on ) ) ^ 0 }
