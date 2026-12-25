// names_that_are_linked_are_handed_the_old_value_runs_clean: `: String v ( id a )  : String w v  = x ? c a b  = a …`: a name of an owner, or of one that is linked, goes on reading the old value
// The other side of the refusals of AGORA-1838; `= x ? c a b` was refused on main ec5b67431.
// map: §7.6 | A1 | runs-clean | - | AGORA-1838: names codegen links to an owner
$ `stdlib/core/string.nu`

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ id String x → String { ^ x }

@ ido ? String x → ?String { ^ x }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk ) }

@ f b c → i {
    : ~ String a ( mk ) : String b ( mk )
    : String v ( id a ) : String w v
    : ~ String x ( mk ) = x ? c a b
    = a ( string_from `another` )
    ^ + + ( string_len w ) ( string_len x ) ( string_len a )
}

@ main → i { ( nurl_println_int + ( f T ) ( f F ) ) ^ 0 }
