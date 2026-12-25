$ `stdlib/core/string.nu`

: D { String v i t }
: W { D c i k }

% Drop D { @ drop D x → v { ( nurl_print `d` ) } }

@ mk → D { ^ @ D { ( string_from `a text long enough to be on the heap` ) 1 } }

@ look W w → i { ^ ( string_len . . w c v ) }

@ go D p → i { ^ ( look @ W { p 1 } ) }

@ main → i { ( nurl_println_int ( go ( mk ) ) ) ^ 0 }
