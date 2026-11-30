// inout_field_taken_then_a_sibling_field_stored: `( take . . h in buf )` then a store into `. h other`, a sibling of `. h in`: the taken field is still empty when the function ends.
// Guard for AGORA-1061: only the paths under the stored one are given a value again.
// map: §2.12 | A2 | rejected | - | AGORA-1061 guard: a store into a sibling path does not refill a taken field
$ `stdlib/core/vec.nu`

: Inner { ( Vec u ) buf }
: Holder { Inner in Inner other }

@ take sink ( Vec u ) v → v {}

@ cycle inout Holder h → v {
    ( take . . h in buf )
    = . h other @ Inner { ( vec_new [u] ) }
}

@ main → i { : ~ Holder h @ Holder { @ Inner { ( vec_new [u] ) } @ Inner { ( vec_new [u] ) } } ( cycle h ) ^ 0 }
