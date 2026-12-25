// returned_literal_with_a_closure_or_a_slice_of_its_own_beside_a_lent_string_leaked: `^ @ R { p \ → i { ^ k } }`, `^ @ Q { p [i | 1 2] }`: the literal was told as a lend of p, and nobody released the environment or the buffer.
// map: §7.6 | A2 | runs-clean | - | AGORA-1494: a closure's environment and a slice's buffer are the literal's own beside a lent field; it takes the parameter over
$ `stdlib/core/string.nu`

: R { String a ( @ i ) f i n }
: Q { String a [i s i n }

@ mk i n → String { ^ ( string_from ? > n 0 `a text long enough for a block of its own` `another text long enough for one` ) }

@ part Q q i k → R { ^ @ R { . q a \ → i { ^ k } 1 } }

@ clo String p i k → R { ^ @ R { p \ → i { ^ k } 1 } }

@ sli String p → Q { ^ @ Q { p [i | 1 2 3] 1 } }

@ main → i {
    : R r ( clo ( mk 1 ) 5 )
    : ( @ i ) g . r f
    : Q q ( sli ( mk 2 ) )
    : R t ( part q 6 )
    ( nurl_println_int + ( g ) + ( string_len . r a ) + . . q s length ( string_len . t a ) )
    ( nurl_println ( string_data . q a ) )
    ^ 0
}
