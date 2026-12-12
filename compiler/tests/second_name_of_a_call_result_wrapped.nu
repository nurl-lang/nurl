// A second name given whole the value of a binding of a call that is its
// caller's own on some calls and a lend on the others (`: R s r` of `: R
// r ( either a c )`) is such a binding itself: wrapped and handed back,
// it lends what it may borrow, and the function takes none of its
// arguments over. Read as a handle the literal holds, the function took
// the caller's argument over on entry and released it on the runs the
// call made a fresh value (AGORA-1241). Where the first name is a `: ~`
// binding the second is a cursor over it, owned per run by its flag and by
// identity - also over a cursor of it, and after `=` gives the first name
// the parameter or another such call's value; answered "lent", the fresh
// value handed over with the result leaked. Each shape runs with either
// lending and making a fresh value; run under the sanitizer corpus with
// leak detection: every fresh value is released once, the lent one never.
$ `stdlib/core/string.nu`

: R { String name i n }

@ pick String a → String { ^ a }

@ either String a i c → String {
    ? == c 0 { ^ ( string_from `fresh, and long enough for the heap` ) } {}
    ^ ( pick a )
}

@ pickr R a → R { ^ a }

@ eitherr R a i c → R {
    ? == c 0 { ^ @ R { ( string_from `a fresh struct's name, on the heap` ) 7 } } {}
    ^ ( pickr a )
}

// A second name, wrapped.
@ second String a i c → ?String {
    : String r ( either a c )
    : String s r
    ^ @ ?String { T s }
}

// A third name, beside an early None.
@ third String a i c → ?String {
    : ~ String r ( either a c )
    : String s r
    : String t s
    ? == c 7 { ^ @ ?String { F # String 0 } } {}
    ^ @ ?String { T t }
}

// The first name re-pointed at the parameter after the second took its
// value.
@ repointed String a i c → ?String {
    : ~ String r ( either a c )
    : String s r
    = r a
    ^ @ ?String { T s }
}

// A struct, re-pointed the same way.
@ repointedr R a i c → ?R {
    : ~ R r ( eitherr a c )
    : R s r
    = r a
    ^ @ ?R { T s }
}

// The first name given another such call's value after the second took
// its own: the second holds the first call's value, by its flag.
@ rebound String a i c → ?String {
    : ~ String r ( either a c )
    : String s r
    = r ( either a c )
    ^ @ ?String { T s }
}

// In a loop: the second name of the round before is handed back.
@ looped String a i c → ?String {
    : ~ i k 0
    : ~ String r ( either a c )
    ~ < k 2 {
        : String s r
        = r ( either a c )
        = k + k 1
        ? == k 2 { ^ @ ?String { T s } } {}
    }
    ^ @ ?String { F # String 0 }
}

@ len ? String o → i {
    ?? o { T s → ^ ( nurl_str_len ( string_data s ) ) F → ^ 0 }
}

@ main → i {
    : String keep ( string_from `kept by main, long enough for the heap` )
    : R keepr @ R { ( string_from `kept by main in a struct, on the heap` ) 3 }
    : ~ i total 0
    : ~ i k 0
    ~ < k 3 {
        : ~ i c 0
        ~ < c 2 {
            = total + total ( len ( second keep c ) )
            = total + total ( len ( third keep c ) )
            = total + total ( len ( repointed keep c ) )
            = total + total ( len ( rebound keep c ) )
            = total + total ( len ( looped keep c ) )
            : ?R o ( repointedr keepr c )
            ?? o { T s → = total + total + ( nurl_str_len ( string_data . s name ) ) . s n F → {} }
            = c + c 1
        }
        = k + k 1
    }
    ( nurl_println_int total )
    ( nurl_println ( string_data keep ) )
    ( nurl_println ( string_data . keepr name ) )
    ^ 0
}
