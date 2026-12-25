// literal_argument_over_a_local_struct_handed_back_whole_runs_clean: `: R c …  : S s ( keep @ S { c 1 } )`, keep handing its argument back: c went into the literal and with it into the result, which nobody released. The same in an option, for a type with a destructor and through a generic; and an option literal leaked whole where the call made a new one instead.
// Read by the call only, or in part, `c` stays its binding's.
// map: §7.6 | A2 | runs-clean | - | AGORA-1809
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

: R { String v i t }

: S { R c i k }

: D { K c i k }

@ ms → R { ^ @ R { ( string_from `a text long enough to be on the heap` ) 1 } }

@ keep S m → S { ^ m }

@ keepo ? R m → ?R { ^ m }

@ keepd D m → D { ^ m }

@ named D m → D { : D q m ^ q }

@ gen [A] A m → A { ^ m }

@ maybe ? R m b c → ?R { ? c { ^ m } {} ^ @ ?R { T ( ms ) } }

@ part D m → K { ^ . m c }

@ size S m → i { ^ ( string_len . . m c v ) }

@ main → i {
    : R a ( ms )
    : S s ( keep @ S { a 1 } )
    ( nurl_println ( string_data . . s c v ) )
    : R b ( ms )
    ?? ( keepo @ ?R { T b } ) { T r → { ( nurl_println ( string_data . r v ) ) } F → {} }
    : R d ( ms )
    ( nurl_println_int ( size ( gen [S] @ S { d 1 } ) ) )
    : K k ( mk 1 )
    : D q ( keepd @ D { k 1 } )
    : K l ( mk 2 )
    ( nurl_println_int + . . q c n . . ( named @ D { l 1 } ) c n )
    : ( Vec i ) xs ( vec_of_two )
    ~ x xs {
        : R e ( ms )
        ?? ( maybe @ ?R { T e } == x 1 ) { T r → { ( nurl_println_int ( string_len . r v ) ) } F → {} }
        ?? ( maybe @ ?R { T ( ms ) } == x 1 ) { T r → { ( nurl_println_int ( string_len . r v ) ) } F → {} }
    }
    : R f ( ms )
    ( nurl_println_int + ( size @ S { f 1 } ) ( string_len . f v ) )
    : K g ( mk 3 )
    ( nurl_println_int . ( part @ D { g 1 } ) n )
    ( nurl_println_int . g n )
    ^ 0
}

@ vec_of_two → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 1 ) ( vec_push [i] v 2 ) ^ v }
