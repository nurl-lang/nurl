// (AGORA-2164) An element of a Vec read in its place, in a loop: the slot it is put in is a view of
// what the Vec holds, with no drop flag and no release.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Row { String name i n }

@ found ( Vec Row ) rows s name → i {
    ~ row rows { ? ( string_eq . row name ( string_from name ) ) { ^ . row n } {} }
    ^ -1
}

@ main → i {
    : ( Vec Row ) rows ( vec_new [Row] )
    ( vec_push [Row] rows @ Row { ( string_from `a` ) 1 } )
    ( vec_push [Row] rows @ Row { ( string_from `b` ) 2 } )
    ( nurl_println_int + ( found rows `b` ) ( found rows `c` ) )
    ^ 0
}
