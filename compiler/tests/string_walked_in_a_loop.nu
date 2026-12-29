// string_walked_in_a_loop.nu — a string read with nurl_str_get in a loop
// costs what one strlen does: the compiler keeps, beside the binding, how
// much of the string holds no NUL (`;swk`, __swk_lower). What is known has
// to go when the binding is given another string, in every way it can be:
// each case here reads wrong bytes, or past the end, if it does not.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/utf8.nu`

@ show s what i v → v { ( nurl_print what ) ( nurl_print ` ` ) ( nurl_println_int v ) }

// The plain walk, its length asked every round.
@ count_nl s src → i {
    : ~ i k 0
    : ~ i c 0
    ~ < k ( nurl_str_len src ) {
        ? == ( nurl_str_get src k ) 10 { = c + c 1 } {}
        = k + k 1
    }
    ^ c
}

// Up to the NUL, then far past it, before the start, and back.
@ around s src → i {
    : ~ i sum 0
    : ~ i k 0
    ~ < k 400 { = sum + * sum 3 ( nurl_str_get src % * k 37 101 ) = sum & sum 1048575 = k + k 1 }
    = k -5
    ~ < k 3 { = sum + * sum 3 ( nurl_str_get src k ) = k + k 1 }
    ^ sum
}

// The binding is made anew each round of an outer loop: often at the address
// the last round's string had, and shorter than it was.
@ rounds → i {
    : ~ i sum 0
    : ~ i j 9
    ~ >= j 0 {
        : s line ( nurl_str_slice `abcdefghijklmnop` 0 j )
        : ~ i k 0
        ~ < k 16 { = sum + sum ( nurl_str_get line k ) = k + k 1 }
        ~ != 0 ( nurl_str_get line - k 16 ) { = k + k 1 }
        = sum + * sum 2 - k 16
        = j - j 1
    }
    ^ sum
}

// Given a shorter string while it is walked.
@ given_another → i {
    : ~ s w ( nurl_str_cat `0123456789` `0123456789` )
    : ~ i sum 0
    : ~ i k 0
    ~ < k 20 {
        = sum + sum ( nurl_str_get w k )
        ? == k 12 { = w ( nurl_str_cat `x` `yz` ) } {}
        = k + k 1
    }
    ^ + * sum 100 ( nurl_str_len w )
}

// …on one arm only, and by a join.
@ given_on_an_arm i n → i {
    : ~ s w ( nurl_str_cat `aaaaaaaa` `aaaaaaaa` )
    : ~ i sum 0
    : ~ i k 0
    ~ < k n {
        = w ? == % k 5 4 ( nurl_str_slice w 0 - ( nurl_str_len w ) 3 ) w
        = sum + sum ( nurl_str_get w k )
        = k + k 1
    }
    ^ sum
}

// A closure gives it another value, and is called in the loop.
@ given_by_a_closure → i {
    : ~ s w ( nurl_str_cat `0123456789` `abcdef` )
    : ~ i sum 0
    : ~ i k 0
    : ( @ v ) cut \ → v { = w ( nurl_str_cat `q` `r` ) }
    ~ < k 16 {
        = sum + sum ( nurl_str_get w k )
        ? == k 9 { ( cut ) } {}
        = k + k 1
    }
    ^ sum
}

// Walked in a closure that captured it, and given another value by one it
// calls.
@ walked_in_a_closure → i {
    : ~ s w ( nurl_str_cat `0123456789` `abcdefghijklmnopqrstuvwxyz` )
    : ( @ v ) cut \ → v { = w ( nurl_str_cat `q` `r` ) }
    : ( @ i ) walk \ → i {
        : ~ i sum 0
        : ~ i k 0
        ~ < k 36 {
            = sum & + * sum 3 ( nurl_str_get w k ) 65535
            ? == k 9 { ( cut ) } {}
            = k + k 1
        }
        = w ( nurl_str_cat w `z` )
        ^ sum
    }
    ^ ( walk )
}

// A view of a String, and the String longer after it.
@ of_a_string → i {
    : String b ( string_from `ab` )
    : ~ i sum 0
    : ~ i j 0
    ~ < j 6 {
        : s v ( string_data b )
        : ~ i k 0
        ~ != 0 ( nurl_str_get v k ) { = sum + sum ( nurl_str_get v k ) = k + k 1 }
        ( string_push_str b `cd` )
        = j + j 1
    }
    ^ sum
}

// The walk is the value the function returns.
@ first_at_or_after s src i from i c → i {
    : ~ i k from
    ~ T {
        : i b ( nurl_str_get src k )
        ? | == b 0 == b c { ^ ( nurl_str_get src + k 1 ) } {}
        = k + k 1
    }
    ^ 0
}

// A null string is an empty one.
unsafe @ none → s { ^ # s 0 }

@ of_a_null s t → i {
    : ~ i sum 0
    : ~ i k 0
    ~ < k 3 { = sum + sum ( nurl_str_get t k ) = k + k 1 }
    ~ < k ( nurl_str_len t ) { = k + k 100 }
    ^ + sum k
}

@ count_cps s src → i {
    : ( Slice u ) src_v ( slice_of_str src )
    : i n ( slice_len [u] src_v )
    : ~ i p 0
    : ~ i c 0
    ~ < p n {
        : Utf8Dec d ( utf8_decode_at src_v p )
        = p + p ? > . d width 0 . d width 1
        = c + c 1
    }
    ^ c
}

// 2 MB of text, walked byte by byte with its length asked every round: by
// the square of its size this takes minutes.
@ long_text → i {
    : String b ( string_new )
    : ~ i j 0
    ~ < j 125000 { ( string_push_str b `sixteen bytes…` ) = j + j 1 }
    ^ ( count_nl ( string_data b ) )
}

@ main → v {
    ( show `newlines` ( count_nl `a\nb\nc\n` ) )
    ( show `around` ( around `The quick brown fox jumps over the lazy dog, twice: over it and back.` ) )
    ( show `around, empty` ( around `` ) )
    ( show `rounds` ( rounds ) )
    ( show `given another` ( given_another ) )
    ( show `given on an arm` ( given_on_an_arm 16 ) )
    ( show `given by a closure` ( given_by_a_closure ) )
    ( show `walked in a closure` ( walked_in_a_closure ) )
    ( show `of a String` ( of_a_string ) )
    ( show `returned` ( first_at_or_after `key=value` 0 61 ) )
    ( show `of a null` ( of_a_null ( none ) ) )
    ( show `code points` ( count_cps `äö€x` ) )
    ( show `long text` ( long_text ) )
}
