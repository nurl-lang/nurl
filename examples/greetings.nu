// greetings.nu — text built from pieces: literals, joins and lengths
//
// Demonstrates:
//   - Joining texts with nurl_str_cat / nurl_str_cat3
//   - Measuring a text with nurl_str_len
//   - Printing a text a binding holds
//
// Build & run:
//   ./nurl.sh examples/greetings.nu greetings && ./greetings

$ `stdlib/core/string.nu`

@ main → i {
    : s name `world`
    : s g ( nurl_str_cat3 `Hello, ` name `!` )
    ( nurl_println g )
    ( nurl_print `length: ` )
    ( nurl_println_int ( nurl_str_len g ) )
    : s twice ( nurl_str_cat g ` again` )
    ( nurl_println twice )
    ( nurl_print `total: ` )
    ( nurl_println_int + ( nurl_str_len g ) ( nurl_str_len twice ) )
    ^ 0
}
