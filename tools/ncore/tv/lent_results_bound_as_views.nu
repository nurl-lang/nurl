$ `stdlib/core/string.nu`

// (AGORA-1126) A caller binds the result of a function that lends its one
// argument back whole (fwd) as a view of the argument: no drop flag, never
// released. The owner, s, is released once, at the end. A result that may
// be either of two arguments (pick) is a view of both: a read of it reads
// each block. A join of views of two blocks (a phi) is refused.

@ fwd String x → String { ^ x }

@ pick String a String b i k → String {
    ? > k 0 { ^ a } {}
    ^ b
}

// a result of one of two arguments bound: a view of both
@ either i k → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String t ( string_from `a string long enough for the heap, two` )
    : String q ( pick s t k )
    ^ ( string_len q )
}

// a view of both handed to fwd: its result is a view of both too, and a
// read of it reads each block
@ either_fwd i k → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String t ( string_from `a string long enough for the heap, two` )
    : String q ( pick s t k )
    : String r ( fwd q )
    ^ ( string_len r )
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

// a view of both, given a view of s alone in a loop: the loop's header
// joins paths whose slot q holds views of different blocks, which the
// model cannot join; tv refuses it (unsupported), never a mismatch
@ loop_either i k → i {
    : String s ( string_from `a string long enough for the heap, one` )
    : String t ( string_from `a string long enough for the heap, two` )
    : ~ String q ( pick s t k )
    : ~ i n 0
    ~ < n 3 {
        = n + n ( string_len q )
        = q ( fwd s )
    }
    ^ n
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
    ^ + + + + + + ( string_len r ) ( either 1 ) ( either_fwd 0 ) ( loop_either 1 ) ( joined 0 ) ( across 1 ) ( either_read 1 )
}
