// element_without_a_copy_outlives_its_block: an element given to an outer binding, in a block at whose end its Vec dies, is copied; one that cannot be copied has to be refused, or the outer binding reads what the Vec released.
// map: §2.2 | A1 | rejected | - | AGORA-1471: an element with a `% Drop` of its own given to a binding that outlives its Vec
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Conn { String name }

% Drop Conn { @ drop Conn c → v { ( nurl_println_int ( string_len . c name ) ) } }

@ main → i {
    : Conn keep @ Conn { ( string_from `the first connection, long enough for a block` ) }
    : ~ Conn e keep
    ? > ( nurl_str_len `ab` ) 1 {
        : ( Vec Conn ) xs ( vec_new [Conn] )
        ( vec_push [Conn] xs @ Conn { ( string_from `the second connection, long enough for a block` ) } )
        ?? ( vec_get [Conn] xs 0 ) { T x → { = e x } F → {} }
    } {}
    ( nurl_println_int ( string_len . e name ) )
    ^ 0
}
