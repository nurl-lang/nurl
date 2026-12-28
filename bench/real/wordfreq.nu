// wordfreq — the words of a text counted and the most frequent printed.
//
// Reads the whole file, lower-cases it, cuts it into words, counts them in
// a map of owned Strings and sorts the counts.
// Usage: wordfreq <text>
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/fs.nu`

: Count { String word i n }

@ is_word i c → b { ^ | & >= c 97 <= c 122 & >= c 48 <= c 57 }

@ main → i {
    : String raw ?? ( read_file ( nurl_argv_get 1 ) ) { T x → x F _ → { ( nurl_println `cannot read` ) ^ 1 } }
    : String text ( string_to_lower raw )
    : ( @ i String ) hash \ String k → i { ^ ( hash_string ( string_data k ) ) }
    : ( @ b String String ) eq \ String a String b → b { ^ ( string_eq a b ) }
    : ( HashMap String i ) counts ( map_new [String i] )
    : i n ( string_len text )
    : ~ i words 0
    : ~ i at 0
    ~ < at n {
        ~ & < at n ! ( is_word ( string_get text at ) ) { = at + at 1 }
        : i from at
        ~ & < at n ( is_word ( string_get text at ) ) { = at + at 1 }
        ? > at from {
            : String w ( string_substr text from - at from )
            = words + words 1
            : i seen ?? ( map_get [String i] counts w hash eq ) { T k → k F → 0 }
            ( map_set [String i] counts w + seen 1 hash eq )
        } {}
    }
    : ( Vec Count ) all ( vec_new [Count] )
    ( map_each [String i] counts \ String w i c → v { ( vec_push [Count] all @ Count { ( string_clone w ) c } ) } )
    ( sort_by [Count] all \ Count a Count b → i {
        ? != . a n . b n { ^ - . b n . a n } {}
        ^ ( nurl_str_cmp ( string_data . a word ) ( string_data . b word ) )
    } )
    ( nurl_print_int words ) ( nurl_print ` words, ` )
    ( nurl_print_int ( vec_len [Count] all ) ) ( nurl_print ` distinct\n` )
    : ~ i k 0
    ~ & < k 10 < k ( vec_len [Count] all ) {
        : Count c ( vec_at [Count] all k )
        ( nurl_print ( string_data . c word ) ) ( nurl_print ` ` ) ( nurl_println_int . c n )
        = k + k 1
    }
    ^ 0
}
