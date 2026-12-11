// binding_of_a_per_call_struct_viewing_its_own_string_handed_back_in_a_literal_runs_clean: `: R r ( either a c )  ^ @ ?R { T r }`, R a String and a slice viewing it, either lending a on some calls and making a fresh R on the others
// Closed: the binding moves into the literal as the move leaves it, rebased onto the field it went to (what it views of itself is viewed of the field), and the literal lends what it may borrow - no stale view, and nothing of the parameter taken over (review of github#2747).
// main 37416f266: accepted; ASan: heap-use-after-free - wb took a over on entry and released the caller's R on the runs either made a fresh one.
// map: §2.8 | A2 | runs-clean | - | AGORA-1227: `: R r ( either a c )  ^ @ ?R { T r }`, R a String and a slice viewing it
$ `stdlib/core/string.nu`

: R { String b ( Slice u ) v }

@ pick R a → R { ^ a }

@ mk → R {
    : String s ( string_from `fresh, long enough for the heap` )
    ^ @ R { s ( slice_of_str ( string_data s ) ) }
}

@ either R a i c → R {
    ? == c 0 { ^ ( mk ) } {}
    ^ ( pick a )
}

@ wb R a i c → ?R {
    : R r ( either a c )
    ^ @ ?R { T r }
}

@ main → i {
    : R keep ( mk )
    : ?R u ( wb keep 0 )
    ?? u { T x → ( nurl_println_int + ( slice_len [u] . x v ) ( slice_byte . x v 0 ) ) F → {} }
    : ?R w ( wb keep 1 )
    ?? w { T x → ( nurl_println_int + ( slice_len [u] . x v ) ( slice_byte . x v 0 ) ) F → {} }
    ( nurl_println ( string_data . keep b ) )
    ^ 0
}
