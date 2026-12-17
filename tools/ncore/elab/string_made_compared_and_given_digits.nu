// (AGORA-1306) The standard library's string calls the certificate takes as
// proved rows: `string_new` and `string_with_cap` an empty string, a fresh
// buffer (`.new .int`; the count read first, then the count or size check's
// panic, `.ite .any`), `string_push_int` a number's text appended through a
// borrow (string_push_char's push), `string_eq` two strings read and a
// number answered. C.Elab's intrStringP.
$ `stdlib/core/string.nu`

@ count_of i n → i { ^ + n 3 }

@ main → i {
    : ~ String a ( string_new )
    ( string_push_int a 42 )
    : ~ String b ( string_with_cap 8 )
    ( string_push_int b 42 )
    : ~ String c ( string_with_cap ( count_of 2 ) )
    ( string_push_int c -7 )
    : i k ? ( string_eq a b ) 0 1
    ( nurl_println ( string_data c ) )
    ^ + k ? ( string_eq a c ) 1 0
}
