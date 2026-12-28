// `( show o { = o … = m … 4 } )`: `o`, a `?s`, views the string of `m`; the block gives both a new value.
// Closed: `o` was read as if the call took it after the block. AGORA-1926. ASan: use after free.
// map: §2.10, §2.13 | A3 | rejected | - | an option argument views where it stands what its binding views there
$ `stdlib/core/string.nu`

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show ? s o i k → v { ( nurl_println_int ?? o { T v → + k ( nurl_str_len v ) F → k } ) }

@ main → i {
    : ~ s m ( mk `one` )
    : ~ ? s o @ ?s { T m }
    ( show o { = o @ ?s { F } = m ( mk m ) 4 } )
    ^ 0
}
