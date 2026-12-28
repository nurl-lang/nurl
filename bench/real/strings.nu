// strings — text built, cut, searched, replaced, joined and formatted.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fmt.nu`

@ main → i {
    : ~ i bytes 0
    : ~ i hits 0
    : ~ i k 0
    ~ < k 200000 {
        : String line ( fmt3 `{},Item number {},{} units` ( nurl_str_int k ) ( nurl_str_int * k 7 ) ( nurl_str_int % k 97 ) )
        : ( Vec String ) parts ( string_split line `,` )
        : String up ( string_to_upper ( vec_at [String] parts 1 ) )
        : String padded ( string_concat ( string_from `   ` ) ( string_concat up ( string_from `  \t` ) ) )
        : String trimmed ( string_trim padded )
        : String swapped ( string_replace trimmed `NUMBER` `no.` )
        ? ( string_contains swapped `no. 7` ) { = hits + hits 1 } {}
        ? ( string_ends_with line `0 units` ) { = hits + hits 1 } {}
        : ( Vec String ) again ( vec_new [String] )
        ( vec_push [String] again swapped )
        ( vec_push [String] again ( string_clone ( vec_at [String] parts 0 ) ) )
        ( vec_push [String] again ( string_clone ( vec_at [String] parts 2 ) ) )
        : String joined ( string_join again `;` )
        = bytes + bytes ( string_len joined )
        = k + k 1
    }
    : String big ( string_new )
    = k 0
    ~ < k 1000000 {
        ( string_push_str big `x=` )
        ( string_push_int big k )
        ( string_push_char big 59 )
        = k + k 1
    }
    = hits + hits ( string_count big `99;` )
    : String s2 ( string_replace big `;x=` `, ` )
    : String f ( string_new )
    = k 0
    ~ < k 300000 { ( string_push_float f / # f k 7.0 ) ( string_push_char f 10 ) = k + k 1 }
    ( nurl_print_int bytes ) ( nurl_print ` ` ) ( nurl_print_int hits ) ( nurl_print ` ` )
    ( nurl_print_int ( string_len big ) ) ( nurl_print ` ` ) ( nurl_print_int ( string_len s2 ) )
    ( nurl_print ` ` ) ( nurl_println_int ( string_len f ) )
    ^ 0
}
