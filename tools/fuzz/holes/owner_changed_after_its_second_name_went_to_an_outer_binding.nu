// owner_changed_after_its_second_name_went_to_an_outer_binding: 'z' lives on
// with the value of 'y', which 'k' is a second name of, and 'eat' releases it.
// map: §2.2 | A3 | rejected | - | a second name given by '=' to a binding that outlives the owner takes the owner's value along (AGORA-1488)
$ `stdlib/core/string.nu`

@ text → String { ^ ( string_from `a text of its own, long enough` ) }

@ eat sink String x → v {}

@ main → i {
    : ~ String z ( text )
    {
        : ~ String y ( text )
        : ~ String k y
        = z k
        ( eat y )
    }
    ( nurl_println ( string_data z ) )
    ^ 0
}
