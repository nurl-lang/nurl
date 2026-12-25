// match_over_what_a_condition_picks_owns_or_lends_its_payload: `?? ? c { ( mk ) } { ( mk ) } { T v → … }`: the payload of what a `?` picked was nobody's and leaked; picked out of two names, `^` of it handed back what those names release.
// Closed: the payload is owned by the bit the arms of the `?` publish, and lent where they only name what others own: a copy leaves the function. An enum picked so has an owner for the rest of the scope (agora #1439).
// main (before this PR): ASan heap-use-after-free, LeakSanitizer.
// map: §7.6 | A2 | runs-clean | - | the payload of what a `?` picks is owned as the pick is
$ `stdlib/core/string.nu`

: | Shape { Dot Named String }

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mk i t → !String i { ^ ? > t 0 @ !String i { T ( ms t ) } @ !String i { F 5 } }

@ shape i n → Shape { ^ ? == n 0 @ Shape { Dot } @ Shape { Named ( ms n ) } }

@ made i t → !String i { ^ @ !String i { T ?? ? > t 5 { ( mk 1 ) } { ( mk t ) } { T v → v F e → ^ @ !String i { F e } } } }

@ named i t → String {
    : !String i q ( mk t )
    : !String i r ( mk 1 )
    ^ ?? ? > t 5 { r } { q } { T v → v F _ → ( ms 2 ) }
}

@ mixed i t → String {
    : !String i q ( mk t )
    ?? ? > t 5 ( mk 1 ) q { T v → { ^ v } F _ → { ^ ( ms 2 ) } }
}

@ fresh i n → i { ^ ?? ? > n 5 ( shape 1 ) ( shape n ) { Dot → 0 Named m → ( string_len m ) } }

@ either i n → i { : Shape a ( shape 1 ) ^ ?? ? > n 5 a ( shape n ) { Dot → 0 Named m → ( string_len m ) } }

@ main → i {
    : ~ i sum 0
    : ~ i t 0
    ~ < t 8 {
        ?? ( made t ) { T s → { = sum + sum ( string_len s ) } F e → { = sum + sum e } }
        = sum + sum + ( string_len ( named t ) ) ( string_len ( mixed t ) )
        = sum + sum + ( fresh t ) ( either t )
        = t + t 1
    }
    ? != sum 1300 {
        ( nurl_eprintln ( nurl_str_cat `probe check failed: the sum is ` ( nurl_str_int sum ) ) )
        ^ 1
    } {}
    ^ 0
}
