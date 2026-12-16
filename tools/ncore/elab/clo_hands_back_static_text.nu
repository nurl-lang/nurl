// (AGORA-1187) Closures and raw text:
// - a literal's immutable binding captured (`msg`), by value, a view of
//   static text the environment holds (a static capture), handed back by a
//   closure the function returns;
// - closures handing back raw text (a static capture, a literal), whose
//   interface's result is a view the caller copies (nurlc's
//   `__nurl_ownstr`);
// - a closure capturing a `Vec` of Strings.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ make_greeting → ( @ s ) {
    : s msg `hello`
    : ( @ s ) g \ → s { ^ msg }
    ^ g
}

@ main → i {
    : ( @ s ) greet ( make_greeting )
    ( puts ( greet ) )
    : ~ i x 10
    : ( @ s ) show_x \ → s {
        ( puts ( nurl_str_int x ) )
        ^ ``
    }
    ( show_x )
    : ~ ( Vec String ) ws ( vec_new [String] )
    ( vec_push [String] ws ( string_from `a` ) )
    : ( @ i ) count \ → i { ^ ( vec_len [String] ws ) }
    ^ - ( count ) 1
}
