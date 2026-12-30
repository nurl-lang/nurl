// field_behind_a_null_pointer_handed_to_an_inout_parameter: `: *Rec p # *Rec 0  ( bump . p n )` in safe code
// The callee wrote through the pointer: a write at address 8.
// map: §3 | B | rejected | - | AGORA-2068: `. p field` of a raw pointer as an `inout` argument, from safe code
: Rec { i a i n }

@ bump inout i x → v { = x + x 1 }

@ main → i {
    : *Rec p # *Rec 0
    ( bump . p n )
    ^ 0
}
