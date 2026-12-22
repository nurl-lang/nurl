// unicat_categories.nu — stdlib/std/unicat.nu over every codepoint: how many
// each category holds, and a hash of which. The golden's numbers are those
// Python's unicodedata (Unicode 15.0.0, what tools/gen_unicat.py reads) gives.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/unicat.nu`

@ count s name ( @ b i ) is → v {
    : ~ i n 0
    : ~ i h 0
    : ~ i c 0
    ~ < c 1114112 {
        ? ( is c ) {
            = n + n 1
            = h % + * h 31 c 1000003
        } {}
        = c + c 1
    }
    : String o ( string_from name )
    ( string_push_char o 32 ) ( string_push_int o n )
    ( string_push_char o 32 ) ( string_push_int o h )
    ( nurl_println ( string_data o ) )
}

@ main → i {
    ( count `letters` \ i c → b { ^ ( uc_is_letter c ) } )
    ( count `marks` \ i c → b { ^ ( uc_is_mark c ) } )
    ( count `numbers` \ i c → b { ^ ( uc_is_number c ) } )
    ( count `spaces` \ i c → b { ^ ( uc_is_space c ) } )
    ( count `upper` \ i c → b { ^ ( uc_is_upper c ) } )
    ( count `lower` \ i c → b { ^ ( uc_is_lower c ) } )
    ^ 0
}
