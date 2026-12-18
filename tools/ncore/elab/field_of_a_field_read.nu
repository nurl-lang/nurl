// A struct's field of a struct read whole place at a time (AGORA-1187):
// `. . q o b`, the place `v0/o/b`, read through each struct's pairs, a
// `.snd` then a `.fst` and so on (`__field_temp`'s walk, C.Elab's
// fieldWalk), in a computation and bound to a number.

: O { i a i b }
: Q { O o i c }

@ get Q q → i {
    : i x . . q o b
    ^ + + x . . q o a . q c
}

@ main → i {
    : Q q @ Q { @ O { 1 2 } 3 }
    ( nurl_println_int ( get q ) )
    ^ 0
}
