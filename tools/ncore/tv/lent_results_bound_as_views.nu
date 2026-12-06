$ `stdlib/core/string.nu`

// (AGORA-1126) A caller binds the result of a function that lends its one
// argument back whole (fwd) as a view of the argument: no drop flag, never
// released. The owner, s, is released once, at the end. A result that may
// be either of two arguments (pick), or a join of views of two blocks,
// names no one block a read must find alive: tv refuses those callers.

@ fwd String x → String { ^ x }

@ pick String a String b i k → String {
    ? > k 0 { ^ a } {}
    ^ b
}

@ either i k → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String t ( string_from `a string long enough for the heap, two` )
    : String q ( pick s t k )
    ^ ( string_len q )
}

// a result of one of two arguments read where it is made, not bound: a
// read of either block, each of which must still be there
@ either_read i k → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String t ( string_from `a string long enough for the heap, two` )
    ^ ( string_len ( pick s t k ) )
}

@ joined i k → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String t ( string_from `a string long enough for the heap, two` )
    : String q ? > k 0 ( fwd s ) ( fwd t )
    ^ ( string_len q )
}

// a view bound before a branch and read after it: the block it names is
// the one on every path
@ across i k → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String r ( fwd s )
    : ~ i n 0
    ? > k 0 { = n 1 } { = n 2 }
    ^ + n ( string_len r )
}

@ main → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String r ( fwd s )
    ^ + + + + ( string_len r ) ( either 1 ) ( joined 0 ) ( across 1 ) ( either_read 1 )
}
