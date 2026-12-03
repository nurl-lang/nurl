// greetings.nu — text built from pieces: literals, joins and lengths
//
// Demonstrates:
//   - Joining texts with nurl_str_cat / nurl_str_cat3
//   - Measuring a text with nurl_str_len
//   - Handing a text to a function, which borrows it
//   - Printing a text a binding holds
//
// Build & run:
//   ./nurl.sh examples/greetings.nu greetings && ./greetings

$ `stdlib/core/string.nu`

// greet: print a greeting line for `who`, and give back its length.
@ greet s who → i {
    : s g ( nurl_str_cat3 `Hello, ` who `!` )
    ( nurl_println g )
    ^ ( nurl_str_len g )
}

@ main → i {
    : s name `world`
    : i n ( greet name )
    ( nurl_print `length: ` )
    ( nurl_println_int n )
    : s twice ( nurl_str_cat name ` again` )
    ( nurl_println twice )
    : i m ( greet twice )
    ( nurl_print `total: ` )
    ( nurl_println_int + n m )
    ^ 0
}
