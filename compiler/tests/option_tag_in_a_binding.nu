// The tag of an option or a result in a binding (AGORA-1566): `@ ?T { c x }`
// holds x where c is T, and releases it where the option holds nothing (it
// leaked). A result's value goes to the side the tag names (it always went to
// the error's). Every kind of payload, given to the literal: made in place, a
// local, a `sink` parameter. The same for a tag written `F`.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | E { A String B i }
: S2 { String a ( Vec i ) b }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough to live on the heap` ) } }

@ oh b c → ?H { ^ @ ?H { c ( mk 1 ) } }

@ oe b c → ?E { ^ @ ?E { c @ E { A ( string_from `an enum's text long enough for the heap` ) } } }

@ os b c → ?S2 { ^ @ ?S2 { c @ S2 { ( string_from `a struct's text long enough for the heap` ) ( vec_new [i] ) } } }

@ ov b c → ?( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( string_from `in a vec, a text long enough` ) ) ^ @ ?( Vec String ) { c v } }

@ oc b c → ?( @ i ) { : String s ( string_from `captured text, long enough for the heap` ) ^ @ ?( @ i ) { c \ → i { ^ ( string_len s ) } } }

@ oo b c → ?? String { ^ @ ?? String { c @ ?String { T ( string_from `nested, and long enough for the heap` ) } } }

@ rr b c → !H H { ^ @ !H H { c ( mk 5 ) } }

@ is [A] ? A o → v { ( nurl_println ?? o { T x → `some` F → `none` } ) }

@ local b c → ?String { : String s ( string_from `a text long enough to live on the heap` ) ^ @ ?String { c s } }

@ made b c → ?String { ^ @ ?String { c ( string_from `another text long enough for the heap` ) } }

@ sunk b c sink String s → ?String { : ?String o @ ?String { c s } ^ o }

@ show ? String o → v { ?? o { T s → { ( nurl_println ( string_data s ) ) } F → { ( nurl_println `none` ) } } }

@ either b c → !String String { ^ @ !String String { c ( string_from `one of two, long enough for the heap` ) } }

@ texts → v {
    ( show ( local T ) ) ( show ( local F ) ) ( show ( made T ) ) ( show ( made F ) )
    ( show ( sunk T ( string_from `a third one that is long enough` ) ) ) ( show ( sunk F ( string_from `a third one that is long enough` ) ) )
    ?? ( either T ) { T s → { ( nurl_print `ok ` ) ( nurl_println ( string_data s ) ) } F s → { ( nurl_print `err ` ) ( nurl_println ( string_data s ) ) } }
    ?? ( either F ) { T s → { ( nurl_print `ok ` ) ( nurl_println ( string_data s ) ) } F s → { ( nurl_print `err ` ) ( nurl_println ( string_data s ) ) } }
    : b y T
    : ?String z @ ?String { ! y ( string_from `made and dropped, it is long enough` ) }
    ( show z )
}

@ main → i {
    ( texts )
    ( is [H] ( oh T ) ) ( is [H] ( oh F ) )
    ( is [E] ( oe T ) ) ( is [E] ( oe F ) )
    ( is [S2] ( os T ) ) ( is [S2] ( os F ) )
    ( is [( Vec String )] ( ov T ) ) ( is [( Vec String )] ( ov F ) )
    ?? ( oc T ) { T f → { ( nurl_println_int ( f ) ) } F → {} } ?? ( oc F ) { T f → { ( nurl_println_int ( f ) ) } F → { ( nurl_println `none` ) } }
    ( is [? String] ( oo T ) ) ( is [? String] ( oo F ) )
    ?? ( rr T ) { T h → { ( nurl_println `ok` ) } F h → { ( nurl_println `err` ) } }
    ?? ( rr F ) { T h → { ( nurl_println `ok` ) } F h → { ( nurl_println `err` ) } }
    ( is [H] @ ?H { F ( mk 9 ) } )
    ( is [?? String] @ ?? ? String { F @ ?? String { T @ ?String { T ( string_from `three deep, and long enough` ) } } } )
    ^ 0
}
