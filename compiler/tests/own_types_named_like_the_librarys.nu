// own_types_named_like_the_librarys.nu - a program's own String, Box, Rc and
// Set are structs like any other: read by their fields, copied and moved as
// a struct is, and checked (AGORA-1740: the ownership check took them for the
// library's, could not read a field and left the whole program unjudged).
$ `stdlib/core/builtins.nu`
$ `stdlib/core/vec.nu`

: String { s ptr }

: Box [T] { T val }

: Rc [T] { T val i n }

: Set [T] { ( Vec T ) items }

@ held [T] ( Box T ) b → T { ^ . b val }

@ size String t i n → i { ^ * n ( strlen . t ptr ) }

@ of_two i a i b → ( Set i ) {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v a )
    ( vec_push [i] v b )
    ^ @ ( Set i ) { v }
}

@ main → i {
    ( nurl_println_int ( size @ String { `abc` } 2 ) )
    ( nurl_println_int ( held [i] @ ( Box i ) { 6 } ) )
    : ( Rc ( Vec i ) ) r @ ( Rc ( Vec i ) ) { . ( of_two 4 5 ) items 1 }
    ( vec_push [i] . r val 9 )
    ( nurl_println_int ( vec_len [i] . r val ) )
    : ( Set i ) s ( of_two 1 2 )
    ( nurl_println_int ( vec_len [i] . s items ) )
    ^ 0
}
