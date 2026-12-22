// The join an arm ends in yields the arm's own binding, copied where the
// arm ends, or `x` itself: `keep` took `x` over on that path, and `x`
// handed on after it was freed under `keep`.
$ `stdlib/core/string.nu`

@ eat sink String a → i { ^ ( string_len a ) }

@ main → i {
    : String x ( string_from `x` )
    : String y ( string_from `y` )
    : b c ( nurl_str_eq `a` `a` )
    : String keep ? c { : String z ( string_from `z` ) ? ! c z x } y
    : i n ( eat x )
    ^ + n ( string_len keep )
}
