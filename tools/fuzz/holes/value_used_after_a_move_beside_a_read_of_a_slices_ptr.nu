// value_used_after_a_move_beside_a_read_of_a_slices_ptr: a program that reads a slice's `ptr`, `@ [i { . xs ptr 2 }`, was not checked at all: the engine did not know the member and gave the whole module up.
// Refused as without that line.
// map: §2.1 | A1 | rejected | - | AGORA-1740: a module the engine does not judge is no module it accepts
$ `stdlib/core/string.nu`

@ eat sink String s → v {}

@ main → i {
    : [i xs [i | 1 2 3]
    : [i two @ [i { . xs ptr 2 }
    ( nurl_println_int . two 1 )
    : String s ( string_from `a text long enough for the heap` )
    ( eat s )
    ( nurl_println ( string_data s ) )
    ^ 0
}
