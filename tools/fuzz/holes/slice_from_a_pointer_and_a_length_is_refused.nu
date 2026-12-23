// slice_from_a_pointer_and_a_length_is_refused: AGORA-1566, found by hand.
// map: §6.1 | A1 | rejected | - | a slice put together from its parts in safe code: any length over any pointer
@ main → i {
    : [i v [i | 1 2 3]
    : ~ [i w [i | 4 5 6]
    = w @ [i { . v ptr 1000000 }
    : i k 999999
    = . w k 7
    ^ 0
}
