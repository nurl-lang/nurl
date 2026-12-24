// AGORA-1569: syntax regex.nu does not have is refused, not taken for text.
$ `stdlib/ext/regex.nu`

@ show s pattern s text → v {
    ( nurl_print pattern )
    ( nurl_print `  ` )
    ?? ( regex_compile pattern ) {
        T r → {
            ?? ( regex_find r text ) {
                T m → { ( nurl_print_int . m start ) ( nurl_print `+` ) ( nurl_println_int . m len ) }
                F → { ( nurl_println `no match` ) }
            }
        }
        F _ → { ( nurl_println `refused` ) }
    }
}

@ main → i {
    ( show `c{2}` `acc` )
    ( show `a{1,3}` `aaa` )
    ( show `a{,3}` `aaa` )
    ( show `\\bcat` `a cat` )
    ( show `(a)\\1` `aa` )
    ( show `[\\q]` `q` )
    // …and what is text stays text
    ( show `a{x}` `a{x}` )
    ( show `\\{2\\}` `{2}` )
    ( show `\\.\\*\\/` `x.*/` )
    ^ 0
}
