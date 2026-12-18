// A slice of an enum whose variants carry only numbers (AGORA-1343): a
// literal walked by `foreach` and handed to a function that reads its
// length and an element by index, each element matched. A2 takes such an
// enum for a number, its tag, so the slice is one of numbers: the literal
// an owned buffer, the parameter a view of it. Every function proved.

: | Op {
    Lit f
    Neg
    Halt
}

@ weight Op o → i {
    ?? o {
        Lit _ → { ^ 2 }
        Neg → { ^ 1 }
        _ → { ^ 0 }
    }
}

@ last_weight [Op prog → i {
    : i n . prog length
    ? == n 0 { ^ -1 } {}
    : i k - n 1
    : Op o . prog k
    ^ ( weight o )
}

@ main → i {
    : [Op prog [Op | @ Op { Lit 1.5 } @ Op { Neg } @ Op { Halt }]
    : ~ i t 0
    ~ o prog { = t + t ( weight o ) }
    = t + t ( last_weight prog )
    ( nurl_println_int t )
    ^ 0
}
