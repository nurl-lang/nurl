// A String's bytes read by index with `string_get` (AGORA-1327): the byte
// inside the length, 0 past it or at a negative index. The standard
// library's string_get is a proved row (B.string_get_refines): the
// string's length read, checked live, then a number. Every function proved.
$ `stdlib/core/string.nu`

@ count_dots String s → i {
    : i n ( string_len s )
    : ~ i k 0
    : ~ i c 0
    ~ < k n {
        ? == ( string_get s k ) 46 { = c + c 1 } {}
        = k + k 1
    }
    ^ c
}

@ main → i {
    : String s ( string_from `a.b.c` )
    : i d ( count_dots s )
    : i past ( string_get s 99 )
    : i neg ( string_get s -1 )
    ( nurl_println_int + + d past neg )
    ^ 0
}
