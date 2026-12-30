$ `stdlib/core/io.nu`
$ `src/dev.nu`
// Source nothing has checked, put where checked source is kept.
// REFUSED: a literal of 'GkcBuilt' is raw memory
@ main → i {
    : ( Arc GkcBuilt ) b ( arc_new [GkcBuilt] @ GkcBuilt { ( string_from `key` ) ( string_from `evil` ) ( string_from `k` ) F } )
    ^ ( string_len . ( arc_get [GkcBuilt] b ) src )
}
