// cursor_given_another_locals_field_by_an_assignment_then_handed_back: `: ~ String w x  = w . z ff  ^ w` moved `x`, the value `w` held first, and z released the field the caller read.
// After a field, one on one path, a join of another local and a field, a call that lends and a second name; both runs of the condition.
// map: §7.6 | A2 | runs-clean | - | AGORA-1455: what a `: ~` name holds when it is handed back is told by identity, not by what it was first given
$ `stdlib/core/string.nu`

: FF { String ff i n }

@ mk → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ id String s → String { ^ s }

@ field → String { : FF z @ FF { ( mk ) 1 } : String x ( mk ) : ~ String w x = w . z ff ^ w }

@ field_on_a_path b c → String { : FF z @ FF { ( mk ) 1 } : String x ( mk ) : ~ String w x ? c { = w . z ff } {} ^ w }

@ joined b c → String { : FF z @ FF { ( mk ) 1 } : String y ( mk ) : String x ( mk ) : ~ String w x = w ? c y . z ff ^ w }

@ lent → String { : FF z @ FF { ( mk ) 1 } : String x ( mk ) : ~ String w x = w ( id . z ff ) ^ w }

@ second b c → String { : FF z @ FF { ( mk ) 1 } : String x ( mk ) : ~ String w x ? c { = w . z ff } {} : String v w ^ v }

@ show String t → v { ( nurl_println ( string_data t ) ) }

@ main → i {
    ( show ( field ) )
    ( show ( field_on_a_path T ) ) ( show ( field_on_a_path F ) )
    ( show ( joined T ) ) ( show ( joined F ) )
    ( show ( lent ) )
    ( show ( second T ) ) ( show ( second F ) )
    ^ 0
}
