// value_used_after_a_move_beside_a_generic_box_of_the_programs_own: a program with a generic struct named `Box` was not checked at all. The engine took it for the library's, could not read its field and gave the whole module up, and an unjudged module was compiled in silence.
// Refused as under any other name.
// map: §2.1 | A1 | rejected | - | AGORA-1740: a name is the library's type only where the library's file declared it
$ `stdlib/core/string.nu`

: Box [T] { T val }

@ get [T] ( Box T ) b → T { ^ . b val }

@ eat sink String s → v {}

@ main → i {
    ( nurl_println_int ( get [i] @ ( Box i ) { 6 } ) )
    : String s ( string_from `a text long enough for the heap` )
    ( eat s )
    ( nurl_println ( string_data s ) )
    ^ 0
}
