// lend_under_the_name_of_its_owner: an element bound under the name of the Vec it was read from was taken for its own owner, so what stored it kept no copy.
// `out` gets a copy: the inner `s` is part of the outer one.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: `: String s ( vec_at [String] s 0 )` in a block, stored in a binding that outlives both
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ main → i {
    : ~ String out ( string_new )
    {
        : ( Vec String ) s ( vec_new [String] )
        ( vec_push [String] s ( txt ) )
        ? == ( vec_len [String] s ) 1 { : String s ( vec_at [String] s 0 ) = out s } {}
    }
    ( nurl_println_int ( string_len out ) )
    ^ 0
}
