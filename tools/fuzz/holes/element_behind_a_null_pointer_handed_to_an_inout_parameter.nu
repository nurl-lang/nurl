// element_behind_a_null_pointer_handed_to_an_inout_parameter: `: ~ *i p # *i 0  ( bump . p k )` in safe code
// The callee wrote at address `8 * k`: any memory, for a number the program chose.
// map: §3 | B | rejected | - | AGORA-2068: `. p index` of a raw pointer as an `inout` argument, from safe code
@ bump inout i x → v { = x + x 1 }

@ at i k → v {
    : ~ * i p # *i 0
    ( bump . p k )
}

@ main → i {
    ( at 512 )
    ^ 0
}
