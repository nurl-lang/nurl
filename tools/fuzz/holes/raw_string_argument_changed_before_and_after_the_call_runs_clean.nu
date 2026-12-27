// `( show { = m ( mk m ) 4 … } )` before `m` is read, and `= m` after the call: no reader is left.
// Beside AGORA-1926: what is refused there is a value that ends between the read and the call.
// map: §2.10, §2.13 | A3 | runs-clean | - | a new value before the read, or after the call, ends no argument
$ `stdlib/core/string.nu`

@ mk s x → s { ^ ( nurl_str_cat x `made` ) }

@ show i n s x → v { ( nurl_println_int + n ( nurl_str_len x ) ) }

@ main → i {
    : ~ s m ( mk `one` )
    ( show { = m ( mk m ) 4 } m )
    = m ( mk m )
    ( show ( nurl_str_len m ) m )
    ^ 0
}
