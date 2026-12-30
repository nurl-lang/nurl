// toml_error_place.nu — what toml_error says of a text that is no TOML, and
// where; nothing of one that is. And a null string, read as a number, is 0.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/toml.nu`

@ show s text → v { ( nurl_print `[` ) ( nurl_print ( string_data ( toml_error text ) ) ) ( nurl_println `]` ) }

@ main → i {
    ( show `a = 1\n[b]\nc = "x"\n` )
    ( show `` )
    ( show `a = 1\nb = ,\n` )
    ( show `a = 1\r\n[film\r\nfps = 3` )
    ( show `a = "never\nb = 2` )
    ( show `a = "b\\q"` )
    ( show `a = 1\na = 2` )
    ( show `[a]\n[b]\n[a]` )
    ( show `a = 1 b = 2` )
    ( show `a` )
    ( show `x = [1, 2` )
    ( show `= a line that goes on and on, much longer than anybody would like to read in a message about it` )
    ( show `a = 1\na = [\n 1,\n 2\n]\nb = 3` )
    ( show `a = 1\na = 2  # c` )
    ( show `n = "ääää" x` )
    ( show `this_is_a_long_line_of_a_file = "with much in it that is all right so far, really" = 12345` )
    : s z ( getenv `NURL_A_NAME_THAT_IS_NOT_SET` )
    ( nurl_println ( nurl_str_int ( nurl_str_to_int z ) ) )
    ( nurl_println ( nurl_str_float ( nurl_str_to_float z ) ) )
    ^ 0
}
