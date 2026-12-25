// option_of_an_element_bound_whole_and_handed_back_leaves_its_vec_runs_clean:
// `: ?T e ( vec_get [T] v 0 )  ^ e` with v a Vec of this function. The return
// takes the element out of its slot, and looked for it by the bytes of the
// option, tag first: no slot was emptied, and v released what the caller got.
// map: §7.6 | A3 | runs-clean | - | AGORA-1803: an option of an element, bound whole and handed back, is taken out of the Vec that this function drops
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Row { String name i id }
: | Cell { Blank Text String Num i }

@ long i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ names → ( Vec String ) {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( long 1 ) )
    ( vec_push [String] v ( long 2 ) )
    ^ v
}

@ first → ?String { : ( Vec String ) v ( names ) : ?String e ( vec_get [String] v 0 ) ^ e }

@ second_of_two b c → ?String { : ( Vec String ) v ? c ( names ) ( names ) : ?String e ( vec_get [String] v 1 ) ^ e }

@ by_two_names → ?String { : ~ ( Vec String ) v ( names ) : ?String e ( vec_get [String] v 0 ) : ?String g e ^ g }

@ past_the_end → ?String { : ( Vec String ) v ( names ) : ?String e ( vec_get [String] v 7 ) ^ e }

@ row → ?Row {
    : ( Vec Row ) v ( vec_new [Row] )
    ( vec_push [Row] v @ Row { ( long 3 ) 3 } )
    : ?Row e ( vec_get [Row] v 0 )
    ^ e
}

@ cell → ?Cell {
    : ( Vec Cell ) v ( vec_new [Cell] )
    ( vec_push [Cell] v @ Cell { Text ( long 4 ) } )
    : ?Cell e ( vec_get [Cell] v 0 )
    ^ e
}

@ option → ?? String {
    : ( Vec ? String ) v ( vec_new [? String] )
    ( vec_push [? String] v @ ?String { T ( long 5 ) } )
    : ?? String e ( vec_get [? String] v 0 )
    ^ e
}

@ len ? String o → i { ^ ?? o { T x → ( string_len x ) F → -1 } }

@ want i got i is s what → v {
    ? != got is { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) } {}
}

@ main → i {
    ( want ( len ( first ) ) 33 `first` )
    ( want ( len ( second_of_two T ) ) 33 `second_of_two T` )
    ( want ( len ( second_of_two F ) ) 33 `second_of_two F` )
    ( want ( len ( by_two_names ) ) 33 `by_two_names` )
    ( want ( len ( past_the_end ) ) -1 `past_the_end` )
    ( want ?? ( row ) { T x → + ( string_len . x name ) . x id F → -1 } 36 `row` )
    ( want ?? ( cell ) { T x → ?? x { Text y → ( string_len y ) _ → 0 } F → -1 } 33 `cell` )
    ( want ?? ( option ) { T x → ( len x ) F → -2 } 33 `option` )
    ^ 0
}
