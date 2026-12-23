// shadowing_name_that_starts_with_two_underscores: an element bound under the name of the Vec it was read from was taken for its own owner where that name starts with `__`, as the compiler's own do, so what stored it kept no copy.
// `out` and the returned value get copies: the inner `__s` is part of the outer one.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: `: String __s ( vec_at [String] __s 0 )` in a block, stored in a binding that outlives both, and through another name
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ again → String {
    : ( Vec String ) __s ( vec_new [String] )
    ( vec_push [String] __s ( txt ) )
    : String e ( vec_at [String] __s 0 )
    { : String __s e ^ __s }
}

@ main → i {
    : ~ String out ( string_new )
    {
        : ( Vec String ) __s ( vec_new [String] )
        ( vec_push [String] __s ( txt ) )
        ? == ( vec_len [String] __s ) 1 { : String __s ( vec_at [String] __s 0 ) = out __s } {}
    }
    ( nurl_println_int ( string_len out ) )
    ( nurl_println_int ( string_len ( again ) ) )
    ^ 0
}
