// Test: the ways a trait object comes into a call and the ways its method answers,
// beside those of dyn_as_an_argument.nu: a raw text or a Vec of them that views the
// object, `self` handed back, an object that may be handed back and was not, a number
// of it that is put away, a named argument, a block. Each object goes once, and not
// before the last use of what views it.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Res { String t i n }

% Drop Res { @ drop Res r → v { ( nurl_print `~` ) ( nurl_print_int . r n ) ( nurl_print `:` ) } }

: Maker { i n }

@ res i n → Res { ^ @ Res { ( string_from `a name that is long enough for the heap` ) n } }

% Raw [T] { @ raw T self → s @ maybe T self → ?s @ both T self → ( Vec s ) @ num T self → i }

% Raw Res {
    @ raw Res self → s { ^ ( string_data . self t ) }
    @ maybe Res self → ?s { ^ @ ?s { T ( string_data . self t ) } }
    @ both Res self → ( Vec s ) {
        : ( Vec s ) v ( vec_new [s] )
        ( vec_push [s] v ( string_data . self t ) )
        ^ v
    }
    @ num Res self → i { ^ . self n }
}

@ object i n → %Raw { ^ ( dyn Raw ( res n ) ) }

@ sum i a %Raw o i b → i { ^ + + a ( num o ) b }

// One type hands itself back, one a part of it, one makes what it hands back.
% Text [T] { @ text T self → String }

% Text String { @ text String self → String { ^ self } }

% Text Res { @ text Res self → String { ^ . self t } }

% Text Maker { @ text Maker self → String { ^ ( string_from `made` ) } }

% Self [T] { @ me T self → Res }

% Self Res { @ me Res self → Res { ^ self } }

% Self Maker { @ me Maker self → Res { ^ ( res + 100 . self n ) } }

// The object handed over comes back from one type's method and not from the other's.
% Pick [T] { @ pick T self % Raw o i k → %Raw }

% Pick Res { @ pick Res self % Raw o i k → %Raw { ^ ? > k 0 o o } }

% Pick Maker { @ pick Maker self % Raw o i k → %Raw { ^ ( object + . self n k ) } }

// A number out of the object, put away.
% Ids [T] { @ ids T self → ( Vec i ) }

% Ids Res {
    @ ids Res self → ( Vec i ) {
        : ( Vec i ) v ( vec_new [i] )
        ( vec_push [i] v . self n )
        ^ v
    }
}

@ line s what → v { ( nurl_print what ) ( nurl_print `\n` ) }

@ num_line i x → v { ( nurl_println_int x ) }

@ all → v {
    ( line ( raw ( object 1 ) ) )
    ( line ( raw ( dyn Raw ( res 2 ) ) ) )
    ?? ( maybe ( object 3 ) ) { T x → { ( line x ) } F → {} }
    ( line ( vec_at [s] ( both ( dyn Raw ( res 4 ) ) ) 0 ) )
    ( num_line ( sum b : 100 o : ( dyn Raw ( res 5 ) ) a : 1000 ) )
    ( num_line ( num { : i k 6 ( dyn Raw ( res k ) ) } ) )
    ( num_line ( string_len ( text ( dyn Text ( string_from `a text of its own, on the heap for its length` ) ) ) ) )
    : String part ( text ( dyn Text ( res 7 ) ) )
    ( line ( string_data part ) )
    : String made ( text ( dyn Text @ Maker { 8 } ) )
    ( line ( string_data made ) )
    : Res back ( me ( dyn Self ( res 9 ) ) )
    ( num_line . back n )
    ( num_line . ( me ( dyn Self @ Maker { 10 } ) ) n )
    : %Pick keeps ( dyn Pick ( res 11 ) )
    : %Pick makes ( dyn Pick @ Maker { 12 } )
    : %Raw same ( pick keeps ( dyn Raw ( res 13 ) ) 1 )
    ( num_line ( num same ) )
    : %Raw other ( pick makes ( dyn Raw ( res 14 ) ) 200 )
    ( num_line ( num other ) )
    : ( Vec i ) nums ( ids ( dyn Ids ( res 15 ) ) )
    ( num_line ( vec_at [i] nums 0 ) )
    ( line `the end` )
}

@ main → i {
    ( all )
    ( nurl_print `\n` )
    ^ 0
}
