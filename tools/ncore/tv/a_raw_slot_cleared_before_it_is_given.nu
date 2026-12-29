// (AGORA-2036) A raw text's slot, which nurlc clears before it gives it a value and gives no
// drop flag: `first` keeps a view of its parameter in one, `twice` a text it hands back.
// selftest.sh has the first given a block of its own, and the second lose its text.
$ `stdlib/core/string.nu`

: Named { i n s text }

@ first Named x → i {
    : s t . x text
    ^ + . x n ( nurl_str_get t 0 )
}

@ twice s a → s {
    : s t ( nurl_str_cat a a )
    ^ t
}

// (what makes nurlc ask for a release of raw text by value, which nothing calls)
@ seen s a → i { ^ ( string_len ( string_from ( twice a ) ) ) }

@ main → i {
    : s d ( twice `ab` )
    ^ - + + ( first @ Named { 1 `a` } ) ( nurl_str_len d ) ( seen `cd` ) 106
}
