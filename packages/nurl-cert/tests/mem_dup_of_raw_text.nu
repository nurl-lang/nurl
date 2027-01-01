// AGORA-2246: `mem_dup` of raw text is the text itself, no copy: a function
// with one is assumed.
$ `stdlib/core/string.nu`

@ width s t → i { : s c ( mem_dup t ) ^ ( nurl_str_len c ) }

@ main → i { ^ - ( width `ab` ) 2 }
