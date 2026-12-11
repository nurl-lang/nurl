// A returned option or result whose payload is a call's result, or a
// binding of one, is owned exactly where that call's result is: a wrap
// of `string_from`, of a fresh Vec, beside a `None` or an `Err` holding
// nothing, answers statically "owned" — its callers release it — and
// only a wrap around a call that can lend answers per call (settled at
// module end, `retdynif##`, as `^ ( g x )` is). Marked per call outright,
// env_get, bytes_from_hex and their kind published a per-call answer
// for every call (AGORA-1197). Run under the sanitizer corpus with leak
// detection: every result is released once, the lent one never.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`

: | Pe {
    Blank
    NotDigit
}

// A wrap of a call that never lends, beside a None.
@ name_of s p → ?String {
    ? == 0 ( nurl_str_len p ) { ^ @ ?String { F # String 0 } } {}
    ^ @ ?String { T ( string_from p ) }
}

// A wrap of a binding of such a call, beside an Err holding nothing.
@ digits s p → !( Vec i ) Pe {
    ? == 0 ( nurl_str_len p ) { ^ @ !( Vec i ) Pe { F @ Pe { Blank } } } {}
    : ( Vec i ) v ( vec_new [i] )
    : ~ i k 0
    ~ < k ( nurl_str_len p ) {
        : i c ( nurl_str_get p k )
        ? | < c 48 > c 57 { ^ @ !( Vec i ) Pe { F @ Pe { NotDigit } } } {}
        ( vec_push [i] v - c 48 )
        = k + k 1
    }
    ^ @ !( Vec i ) Pe { T v }
}

// A lend of the caller's String on one path, a fresh one on the other:
// per call, still.
@ pick String a → String { ^ a }

@ either String a i c → String {
    ? == c 0 { ^ ( string_from `fresh` ) } {}
    ^ ( pick a )
}

// A wrap of that call, and of a binding of it: per call, so a caller
// releases the payload only where the call made it fresh, and the String
// it lends stays its owner's. (The binding's wrap released that String on
// the runs the call made a fresh one: AGORA-1227.)
@ wrap_either String a i c → ?String {
    ? == c 2 { ^ @ ?String { F # String 0 } } {}
    ^ @ ?String { T ( either a c ) }
}

@ wrap_bound_either String a i c → ?String {
    ? == c 2 { ^ @ ?String { F # String 0 } } {}
    : String r ( either a c )
    ^ @ ?String { T r }
}

@ main → i {
    : String keep ( string_from `kept by main` )
    : ~ i total 0
    : ~ i k 0
    ~ < k 4 {
        : ?String a ( name_of `a name long enough to need a heap buffer` )
        : ?String b ( name_of `` )
        ?? a { T s → = total + total ( nurl_str_len ( string_data s ) ) F → {} }
        ?? b { T s → = total + total 1000 F → = total + total 1 }
        : !( Vec i ) Pe d ( digits `40213` )
        : !( Vec i ) Pe e ( digits `4x` )
        : !( Vec i ) Pe f ( digits `` )
        ?? d { T v → = total + total ( vec_len [i] v ) F x → {} }
        ?? e { T v → {} F x → = total + total 10 }
        ?? f { T v → {} F x → = total + total 100 }
        : String x ( either keep 0 )
        : String y ( either keep 1 )
        = total + total + ( nurl_str_len ( string_data x ) ) ( nurl_str_len ( string_data y ) )
        : ~ i c 0
        ~ < c 3 {
            : ?String w ( wrap_either keep c )
            : ?String u ( wrap_bound_either keep c )
            ?? w { T s → = total + total ( nurl_str_len ( string_data s ) ) F → = total + total 7 }
            ?? u { T s → = total + total ( nurl_str_len ( string_data s ) ) F → = total + total 7 }
            // (the lent payloads were never released: keep is whole)
            = total + total ( nurl_str_len ( string_data keep ) )
            = c + c 1
        }
        = k + k 1
    }
    ( nurl_println_int total )
    ( nurl_println ( string_data keep ) )
    ^ 0
}
