// (AGORA-1644) A struct of a view and a buffer: the view beside the buffer
// says nothing of it, but a view of the buffer itself ends where it grows.
$ `stdlib/core/string.nu`

: Line { s label i n String text }

@ grow inout Line l → v {
    : s v ( string_data . l text )
    ( string_push_str . l text ` and more than it had room for` )
    ( nurl_println v )
}

@ main → i {
    : String name ( string_from `name` )
    : ~ Line l @ Line { ( string_data name ) 0 ( string_from `ab` ) }
    ( grow l )
    ^ 0
}
