$ `stdlib/core/string.nu`

// AGORA-1263: a call's owned result, bound to a core temporary and moved
// into its binding (`: String a ( g )`). The term moves the temporary into
// `a`; the binary stores the call's register straight into `a`'s slot.
// tv makes the result on its register and moves it into the slot, so main
// is placed in its graph.

@ mk i k → i { ^ + k 1 }

@ g → String { ^ ( string_from `hello` ) }

@ main → i {
    : i n ( mk 2 )
    : String a ( g )
    ^ + n ( string_len a )
}
