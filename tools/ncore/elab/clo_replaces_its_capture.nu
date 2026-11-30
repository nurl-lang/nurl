// clo_replaces_its_capture: AGORA-1095. A closure takes a String binding
// by pointer, moves its value out (`= o p`: codegen hands p's drop flag to
// o) and gives it a new one. The capture is `inout .replace`
// (`__replaces`), the move is `RhsT.moveOwn` out of an `inout .replace`
// parameter, and the closure is called where it is. The owner reads the
// new value after the call.
$ `stdlib/core/string.nu`

@ main → i {
    : ~ String p ( string_from `the value the owner starts with, on the heap` )
    : ( @ v ) f \ → v {
        : ~ String o ( string_from `a value the closure makes for itself, on the heap` )
        = o p
        = p ( string_from `the value the closure leaves the owner, on the heap` )
        ( nurl_println ( string_data o ) )
    }
    ( f )
    ( nurl_println ( string_data p ) )
    ^ 0
}
