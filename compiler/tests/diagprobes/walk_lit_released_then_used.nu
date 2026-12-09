// The walk's own literal check, reached with --walk-decides (the engine
// decides by default and words this case as a view that ended, see
// compiler/tests/diag_lit_released_then_used.nu): one field keeps a view
// of a String a later field of the same literal releases.
$ `stdlib/core/string.nu`

: P { s v i n }

@ eat sink String x → i { ^ ( string_len x ) }

@ main → i {
    : String s ( string_from `abc` )
    : P p @ P { ( string_data s ) ( eat s ) }
    ^ . p n
}
