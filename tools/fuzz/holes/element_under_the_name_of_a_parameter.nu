// element_under_the_name_of_a_parameter: a payload bound under the name of a parameter was taken for that parameter: returned, the copy made of it was reported as the caller's own value, and nobody released it.
// The inner `h` is an element of `v`, and a copy goes back.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a `vec_get` payload named as a parameter is, handed back
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ pick String h → String {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( txt ) )
    ?? ( vec_get [String] v 0 ) { T h → { ^ h } F → {} }
    ^ ( string_new )
}

@ main → i {
    : String own ( string_from `ab` )
    : String r ( pick own )
    ( nurl_println_int ( string_len r ) )
    ( nurl_println_int ( string_len own ) )
    ^ 0
}
