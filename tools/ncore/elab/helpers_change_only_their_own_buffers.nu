// Helpers that change only buffers of their own (AGORA-1187, find's
// push_ansi and join_path): `mark` pushes into a String parameter it is
// handed to change (the translation takes it `inout`), and `joined`
// pushes into a buffer it made, given another fresh one, a call's own
// result, by a move (`= out t`). Each push is a change of the frame's own
// buffer, no change through a borrow (`edit false`), so neither is a
// through-changing function, and a caller may hand them views of its own
// memory.

$ `stdlib/core/string.nu`

@ mark String out s tag → v {
    ( string_push_char out 91 )
    ( string_push_str out tag )
    ( string_push_char out 93 )
}

@ fresh_of s a → String { ^ ( string_from a ) }

@ joined s a s b → String {
    : ~ String out ( string_from a )
    ? > ( nurl_str_len a ) 3 {
        : String t ( fresh_of b )
        = out t
    } {}
    ( string_push_str out b )
    ^ out
}

@ show s path s line → i {
    : String out ( string_new )
    ( mark out path )
    : String j ( joined path line )
    ( string_push_str out ( string_data j ) )
    ( nurl_println ( string_data out ) )
    ^ ( string_len out )
}

@ main → i {
    : String p ( string_from `dir/file` )
    : String l ( string_from `text` )
    ^ ( show ( string_data p ) ( string_data l ) )
}
