// `. s k` and `= . s k v` on a slice `[T` with a runtime index check the
// index against the slice's length (AGORA-1189): past the end, or below 0,
// panics with the index, the length and the line, as slice_at does; the
// panic is recoverable. An unsigned index is reported as its type reads
// it: a u64 of 2^64 - 1 is that number, not -1. Before the fix both compiled to an unchecked GEP —
// a read and a write outside the slice's buffer in safe code.
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ get [i xs i k → i { ^ . xs k }
@ put [i xs i k i v → v { = . xs k v }
@ getu [i xs u64 k → i { ^ . xs k }

@ main → i {
    : [i seed [i | 3 4 5]
    // in range: every element read and written
    : ~ i k 0
    : ~ i s 0
    ~ < k 3 { = . seed k * 2 . seed k = s + s . seed k = k + k 1 }
    ( nurl_println_int s )
    ( nurl_println_int ( get seed 2 ) )
    : !v PanicInfo r1 ( recover \ → v { ( nurl_println_int ( get seed 3 ) ) } )
    ?? r1 { T _ → { ( nurl_println `no panic` ) } F p → { ( nurl_println ( string_data . p msg ) ) } }
    : !v PanicInfo r2 ( recover \ → v { ( nurl_println_int ( get seed -1 ) ) } )
    ?? r2 { T _ → { ( nurl_println `no panic` ) } F p → { ( nurl_println ( string_data . p msg ) ) } }
    : !v PanicInfo w1 ( recover \ → v { ( put seed 9 1 ) } )
    ?? w1 { T _ → { ( nurl_println `no panic` ) } F p → { ( nurl_println ( string_data . p msg ) ) } }
    : !v PanicInfo w2 ( recover \ → v { ( put seed -2 1 ) } )
    ?? w2 { T _ → { ( nurl_println `no panic` ) } F p → { ( nurl_println ( string_data . p msg ) ) } }
    : u64 big # u64 -1
    : !v PanicInfo r3 ( recover \ → v { ( nurl_println_int ( getu seed big ) ) } )
    ?? r3 { T _ → { ( nurl_println `no panic` ) } F p → { ( nurl_println ( string_data . p msg ) ) } }
    // the slice is untouched by the refused writes
    ( nurl_println_int + + ( get seed 0 ) ( get seed 1 ) ( get seed 2 ) )
    ^ 0
}
