// A program's own generic struct named `Vec`, with no import of
// stdlib/core/vec.nu, is a struct of the program's: its instances are
// spelled `%Vec__…` as the library's Vec's are, but they are not that handle.
// Taken for it, the drop glue handed the first field to nurl_vec_drop as a
// Vec's buffer: an `i` first field made a module clang refuses, and a
// pointer first field - here a literal's text - was freed as one
// (AGORA-1192).

: Vec [T] { T a T b }

@ sum ( Vec i ) v → i { ^ + . v a . v b }

@ main → i {
    : ( Vec i ) w @ ( Vec i ) { 1 2 }
    : ( Vec s ) p @ ( Vec s ) { `first` `second` }
    : ~ ( Vec i ) m @ ( Vec i ) { 3 4 }
    = m @ ( Vec i ) { 5 6 }
    ( puts . p a )
    ( puts . p b )
    ^ - + ( sum w ) ( sum m ) 14
}
