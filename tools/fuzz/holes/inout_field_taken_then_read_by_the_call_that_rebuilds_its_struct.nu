// inout_field_taken_then_read_by_the_call_that_rebuilds_its_struct: `( take . . h in buf )` then `= . h in ( rebuild2 . . h in buf )`, `rebuild2` only reading its argument: the read is of the taken field.
// Guard for AGORA-1061 (AGORA-947's rule): the calls that make a store's value are walked before the store, so the read is refused before the store revives the field.
// map: §2.12 | A2 | rejected | - | AGORA-1061 guard: the store's revive comes after the calls that made its value
$ `stdlib/core/vec.nu`

: Inner { ( Vec u ) buf }
: Holder { Inner in }

@ take sink ( Vec u ) v → v {}

@ rebuild2 ( Vec u ) v → Inner { ^ @ Inner { ( vec_new [u] ) } }

@ cycle inout Holder h → v {
    ( take . . h in buf )
    = . h in ( rebuild2 . . h in buf )
}

@ main → i { : ~ Holder h @ Holder { @ Inner { ( vec_new [u] ) } } ( cycle h ) ^ 0 }
