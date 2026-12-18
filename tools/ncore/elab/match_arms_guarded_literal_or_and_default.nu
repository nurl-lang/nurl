// Match arms that more than the variant decides (AGORA-1339): an
// or-pattern (`Sub | Mul`), a guarded arm (`Rect n ? > n 10`), an arm with a
// literal payload (`Rect 3`), each with the arms after it for its variant,
// and a default (`_`) that returns, of an enum of numbers and of one that
// owns a String. The certifier takes a marked arm as a choice between it
// and the arms after it, and runs the default where a variant's arms may
// all fail, in place: every function proved.
$ `stdlib/core/string.nu`

: | Op {
    Add
    Sub
    Mul
    Neg
}

: | Sh {
    Circle f
    Rect i
    Pt
}

: | Msg {
    Text String
    Code i
    Quit
}

@ classify Op o i x → i {
    ?? o {
        Add → { ^ + x 1 }
        Sub | Mul → { ^ - x 1 }
        _ → { ^ 0 }
    }
}

@ area Sh s → i {
    ?? s {
        Rect n ? > n 10 → { ^ 100 }
        Rect n → { ^ n }
        _ → { ^ 0 }
    }
}

@ lit Sh s → i {
    ?? s {
        Rect 3 → { ^ 33 }
        Rect n → { ^ n }
        _ → { ^ 0 }
    }
}

@ code Msg m → i {
    ?? m {
        Code c ? > c 0 → { ^ c }
        Quit → { ^ -1 }
        _ → { ^ 0 }
    }
}

@ main → i {
    : ~ i t 0
    = t + t ( classify @ Op { Sub } 3 )
    = t + t ( lit @ Sh { Rect 3 } )
    = t + t ( area @ Sh { Rect 5 } )
    : Msg m @ Msg { Text ( string_from `hi` ) }
    = t + t ( code m )
    = t + t ( code @ Msg { Code 7 } )
    ( nurl_println_int t )
    ^ 0
}
