// slice_put_together_from_a_pointer_and_a_length: `@ [i { . v ptr 2 }`: two slices that own one buffer, and any length over any pointer
// main ec5b67431: accepted, a view that any length went over; with a slice an owner it would be released twice.
// map: §6.1 | A1 | rejected | - | AGORA-1512, AGORA-1566: a slice put together from its parts in safe code
@ main → i {
    : [i v [i | 1 2 3]
    : [i w @ [i { . v ptr 2 }
    : i k 0
    ( nurl_println_int . w k )
    ^ 0
}
