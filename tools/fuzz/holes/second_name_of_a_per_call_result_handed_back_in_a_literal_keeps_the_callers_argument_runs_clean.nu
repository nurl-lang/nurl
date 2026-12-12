// second_name_of_a_per_call_result_handed_back_in_a_literal_keeps_the_callers_argument_runs_clean: `: String r ( either a c )  : String s r  ^ @ ?String { T s }`, either lending a on some calls and handing back a fresh String on the others
// Closed: a second name given whole the value of a binding of a call that is the caller's own on some calls only is such a binding itself: the literal lends what it may borrow, and the function takes none of its arguments over.
// main 9f8dd721f: accepted; the run corrupts main's String or hangs - f took a over on entry (the engine read the literal as holding a handle of it) and released the caller's String on the runs either made a fresh one.
// map: §2.8 | A2 | runs-clean | - | AGORA-1241: `: String r ( either a c )  : String s r  ^ @ ?String { T s }`, either lending a on some calls and handing back a fresh String on the others
$ `stdlib/core/string.nu`

@ pick String a → String { ^ a }

@ either String a i c → String {
    ? == c 0 { ^ ( string_from `fresh, and long enough for the heap` ) } {}
    ^ ( pick a )
}

@ f String a i c → ?String {
    : String r ( either a c )
    : String s r
    ^ @ ?String { T s }
}

@ main → i {
    : String keep ( string_from `the caller's value, long enough for the heap` )
    : ~ i n 0
    : ~ i k 0
    ~ < k 3 {
        : ?String u ( f keep 0 )
        ?? u { T s → = n + n ( nurl_str_len ( string_data s ) ) F → {} }
        : ?String v ( f keep 1 )
        ?? v { T s → = n + n ( nurl_str_len ( string_data s ) ) F → {} }
        = n + n ( nurl_str_len ( string_data keep ) )
        = k + k 1
    }
    ( nurl_println_int n )
    ( nurl_println ( string_data keep ) )
    ^ 0
}
