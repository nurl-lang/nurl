// `( show w { = w … = m … 4 } )`: `w` views the string of `m`; the block gives both a new value.
// Closed: `w` was read as if the call took it after the block, when it views nothing of `m`. AGORA-1926. ASan: use after free.
// map: §2.10, §2.13 | A3 | rejected | - | a struct argument views where it stands what its binding views there
$ `stdlib/core/string.nu`

: W { s v i n }

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show W w i k → v { ( nurl_println_int + + k . w n ( nurl_str_len . w v ) ) }

@ main → i {
    : ~ s m ( mk `one` )
    : ~ W w @ W { m 1 }
    ( show w { = w @ W { `lit` 2 } = m ( mk m ) 4 } )
    ^ 0
}
