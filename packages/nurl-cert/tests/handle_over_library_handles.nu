// (AGORA-1644) A handle of the program's own over library handles that hold
// its types: an `( Arc State )` in a struct whose `_share` only shares it,
// a map from `String`s to a struct, and a view-free struct sent on a channel.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/hashmap.nu`

: State { String name ( Vec i ) seen }

: Kit { ( Arc State ) st i id }

@ Kit_share Kit k → Kit { ^ @ Kit { ( arc_clone [State] . k st ) . k id } }

@ Kit_drop sink Kit k → v {}

: Entry { String text i hits }

@ kit_new s name i id → Kit {
    ^ @ Kit { ( arc_new [State] @ State { ( string_from name ) ( vec_new [i] ) } ) id }
}

@ kit_id Kit k → i { ^ . k id }

@ enter ( HashMap String Entry ) m s key i n → v {
    : ( @ i String ) hash \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) same \ String x String y → b { ^ ( string_eq x y ) }
    : ?Entry old ( map_set [String Entry] m ( string_from key ) @ Entry { ( string_from key ) n } hash same )
}

@ main → i {
    : Kit a ( kit_new `the shared state of a kit` 3 )
    : Kit b ( Kit_share a )
    : ( HashMap String Entry ) m ( map_new [String Entry] )
    ( enter m `a key long enough for the heap` 4 )
    : ( Channel Entry ) ch ( chan_new [Entry] )
    : b _s ( chan_send [Entry] ch @ Entry { ( string_from `an entry sent on a channel` ) 5 } )
    : i got ?? ( chan_recv [Entry] ch ) { T e → . e hits F → 0 }
    ^ - + ( kit_id a ) + ( kit_id b ) got 11
}
