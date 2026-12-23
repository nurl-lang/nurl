// library_view_of_a_temporary.nu — a view a standard library function hands
// back of a temporary argument keeps that temporary until the call around it
// has returned (docs/MEMORY.md §1), as one of the program's own does
// (AGORA-1464).
$ `stdlib/ext/json.nu`
$ `stdlib/core/string.nu`

@ made s x → Json { ^ ( json_str_lit x ) }

@ mine Json j → s { ^ ?? j { JStr t → ( string_data t ) _ → `` } }

@ name_of Json j → String {
    ^ ( string_from ( json_str_data ?? ( json_obj_get j `name` ) { T v → v F → ( made `nobody, as far as this knows` ) } ) )
}

@ parsed s src → Json {
    ^ ?? ( json_parse src ) { T j → j F _ → ( json_null ) }
}

@ main → i {
    ( nurl_println ( json_str_data ( made `a string made in the argument` ) ) )
    ( nurl_println ( mine ( made `the same, read by the program` ) ) )
    ( nurl_println ( nurl_str_int ( nurl_str_len ( json_str_data ( made `twenty-two characters.` ) ) ) ) )
    : Json a ( parsed `{"name":"Ada, a name of some length"}` )
    : Json b ( parsed `{"other":1}` )
    ( nurl_println ( string_data ( name_of a ) ) )
    ( nurl_println ( string_data ( name_of b ) ) )
    ^ 0
}
