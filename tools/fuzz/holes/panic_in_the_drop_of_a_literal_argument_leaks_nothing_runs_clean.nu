// panic_in_the_drop_of_a_literal_argument_leaks_nothing_runs_clean: the `% Drop` of a field of a literal argument panics at the end of the statement: what the statement made, and the other fields, are released as the stack unwinds
// The fields that wait for the end of the statement stay in the unwind journal until their turn, and so does the value handed back.
// map: §2.14 | A2 | runs-clean | - | AGORA-2254: the `% Drop` of a field of a literal argument panics at the end of the statement: what the statement made, and the other fields, are released as the stack unwinds
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Bomb { String why }

% Drop Bomb { @ drop Bomb b → v { ( nurl_panic `bomb` ) } }

@ bomb → Bomb { ^ @ Bomb { ( string_from `a string that is long enough to be on the heap` ) } }

: Box2 { Bomb m String o s title }

@ title Box2 b → s { ^ . b title }

@ copy s t → String { ^ ( string_from t ) }

@ f → String { ^ ( copy ( title @ Box2 { ( bomb ) ( string_from `another string that is long enough to be on the heap` ) `t` } ) ) }

@ g → s { ^ ( title @ Box2 { ( bomb ) ( string_from `another string that is long enough to be on the heap` ) `t` } ) }

@ main → i {
    : !b PanicInfo a ( recover \ → v { : String x ( f ) ( nurl_println ( string_data x ) ) } )
    : !b PanicInfo b ( recover \ → v { : s x ( g ) ( nurl_println x ) } )
    : !b PanicInfo c ( recover \ → v { : s x ( title @ Box2 { ( bomb ) ( string_from `another string that is long enough to be on the heap` ) `t` } ) ( nurl_println x ) } )
    ( nurl_println `done` )
    ^ 0
}
