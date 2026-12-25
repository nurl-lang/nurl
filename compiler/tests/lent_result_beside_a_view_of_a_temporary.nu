// lent_result_beside_a_view_of_a_temporary.nu - a call whose result lends one
// argument, handed a view of a temporary in another: the temporary is released
// after the call, and nothing is refused (AGORA-1577). Asked only whether the
// result borrows anything, the check refused `( rejoin ( string_data ( made 2
// ) ) l )`. And three things a function's summary must not say: that a field
// read of a parameter may be its caller's own, that a local lent through a call
// is a loan of the caller's, and that an `inout` parameter goes with a field of
// it given away.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Frame { ( Vec i ) data i n }

: Table { ( Vec i ) rows String name i flushes }

% Drop Table { @ drop Table t → v { ( nurl_print `table gone, flushes ` ) ( nurl_println_int . t flushes ) } }

@ made i n → String {
    : String s ( string_from `text ` )
    ( string_push_int s n )
    ^ s
}

@ attach String secret String link → !String String {
    ? > ( string_len secret ) 100 { ^ @ !String String { F ( string_new ) } } {}
    ^ @ !String String { T link }
}

@ of_a_parameter s secret String link → !String String { ^ ( attach ( string_from secret ) link ) }

@ of_a_second_name s secret String link → !String String {
    : String l link
    ^ ( attach ( string_from secret ) l )
}

@ of_a_local s secret s link → !String String {
    : ~ String l ( string_from link )
    ( string_push_str l `!` )
    ^ ( attach ( string_from secret ) l )
}

@ data_of Frame f → ( Vec i ) { ^ . f data }

@ release sink ( Vec i ) v → v {}

@ flush_later inout Table t → i { ^ ( flush t ) }

@ flush inout Table t → i {
    : i n ( vec_len [i] . t rows )
    ( release . t rows )
    = . t rows ( vec_new [i] )
    = . t flushes + . t flushes 1
    ^ n
}

@ show ! String String r → v { ( nurl_println ( string_data ?? r { T l → l F e → e } ) ) }

@ main → i {
    : String link ( made 1 )
    ( show ( of_a_parameter ( string_data ( made 2 ) ) link ) )
    ( show ( of_a_second_name ( string_data ( made 2 ) ) link ) )
    ?? ( of_a_local ( string_data ( made 2 ) ) ( string_data ( made 3 ) ) ) {
        T l → { ( nurl_println ( string_data l ) ) }
        F e → {}
    }
    ( nurl_println ( string_data link ) )
    : Frame f @ Frame { ( vec_new [i] ) 1 }
    ( vec_push [i] . f data 7 )
    : ( Slice i ) s ( slice_from_vec [i] ( data_of f ) )
    ( nurl_println_int ( slice_len [i] s ) )
    : ~ Table t @ Table { ( vec_new [i] ) ( made 4 ) 0 }
    ( vec_push [i] . t rows 5 )
    ( nurl_println_int ( flush_later t ) )
    ( nurl_println_int ( flush_later t ) )
    ( nurl_println ( string_data . t name ) )
    ^ 0
}
