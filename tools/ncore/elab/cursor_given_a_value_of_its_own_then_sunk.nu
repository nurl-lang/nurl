// A `: ~` cursor over a local, read, then given a value of its own: from
// the `assign` on the cursor owns what it was given and the local keeps its
// own (AGORA-1009). The translation reads a fresh variable bound to the
// value from there; each is handed to a `sink` once.
$ `stdlib/core/string.nu`

@ eat sink String s → i { ^ ( string_len s ) }

@ main → i {
    : ~ String s ( string_from `orig, a name long enough for a heap buffer` )
    : ~ String e s
    ( nurl_println_int ( string_len e ) )
    = e ( string_from `replaced, a name long enough for a heap buffer` )
    ( nurl_println_int + ( string_len e ) ( eat s ) )
    ( nurl_println_int ( eat e ) )
    ^ 0
}
