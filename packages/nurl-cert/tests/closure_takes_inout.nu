// (AGORA-1319) A closure that takes a struct `inout` (passed by its address,
// `%P addrspace(0)*`): its interface takes the argument as a function's
// `inout` parameter (`.inout .replace`), and so does its code; a caller
// hands it a binding of its own. The program translates, the term the
// kernel's own (before: "a nested or pointer type").
: P { i pos i n }

@ run ( @ i inout P ) f → i {
    : ~ P p @ P { 0 0 }
    : i a ( f p )
    : i b ( f p )
    ^ - + a b 3
}

@ main → i {
    ^ ( run \ inout P q → i { = . q pos + . q pos 1 ^ . q pos } )
}
