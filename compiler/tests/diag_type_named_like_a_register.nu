// A type of the program's own may not be named 'r' and digits: that is
// how the compiler names its own values in the code it writes ('%r24'),
// and the passes that rewrite that code by spelling (the late flag fold,
// a versioned loop's copy) took the type for the value — LLVM rejected
// the module.
: r24 { i a i b }

@ main → i {
    : r24 w @ r24 { 1 2 }
    ^ . w a
}
