// The byte at an index of a text, `nurl_str_get`: of a struct's text field
// at its number field, and of a literal at a negative index (0). The call
// is the library's row, B.nurl_str_get_refines: the index read, the text's
// read checked live, then a number. Before, it was a library function
// assumed, and its raw reads kept every other library function a stub too
// (AGORA-1337).
$ `stdlib/core/string.nu`

: Cursor { s text i pos }

@ peek Cursor c → i {
    ? >= . c pos ( nurl_str_len . c text ) { ^ 0 } {}
    ^ ( nurl_str_get . c text . c pos )
}

@ main → i {
    : String t ( string_from `hello` )
    : Cursor c @ Cursor { ( string_data t ) 1 }
    : i b ( peek c )
    : i z ( nurl_str_get `abc` -1 )
    ( nurl_println_int + b z )
    ^ 0
}
