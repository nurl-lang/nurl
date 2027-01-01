// AGORA-2246: `mem_dup` of raw text is the text itself: what it hands back is
// read after the String under it got another value, so no certificate.
$ `stdlib/core/string.nu`

@ same s x → s { : s y ( mem_dup x ) ^ y }

@ main → i {
    : ~ String o ( string_from `some longer text, on the heap` )
    : s c ( same ( string_data o ) )
    = o ( string_from `z` )
    ^ - ( nurl_str_len c ) 29
}
