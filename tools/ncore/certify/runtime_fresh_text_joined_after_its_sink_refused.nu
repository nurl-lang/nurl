$ `stdlib/core/string.nu`

@ eat sink s t → i { ^ ( nurl_str_len t ) }

@ main → i {
    : s d ( nurl_str_int 42 )
    : i n ( eat d )
    : s j ( nurl_str_cat3 `n=` d `;` )
    ^ ( nurl_str_len j )
}
