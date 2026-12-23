// field_with_no_copy_taken_out_of_a_call_s_result: `: Conn c . ( mkp 4 ) c`, a field with a destructor and no copy
// The field leaves the result, whose other field is released there by `drop__Pair.but1` (AGORA-1475).
$ `stdlib/core/string.nu`

: Conn { i fd }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int . c fd ) } }

: Pair { String tag Conn c i n }

@ mkp i n → Pair { ^ @ Pair { ( string_from `tag` ) @ Conn { n } 0 } }

@ taken → i { : Conn c . ( mkp 4 ) c ^ . c fd }

@ main → i { ^ - ( taken ) 4 }
