// payload_that_may_be_the_owner_ends_its_views: `step` hands back c itself or a fresh value, and `= c n` in the arm of its match gives that to c. An element read out of c's Vec before stayed good, and dangles where the value was fresh.
// map: §2.10 | A2 | rejected | - | AGORA-1481: an element read past an `=` of a payload that may be its owner's own value or a fresh one
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: C { ( Vec String ) v i n }

@ fresh → C {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a text long enough for a block of its own` ) )
    ^ @ C { v 1 }
}

@ step C c i k → ?C { ? > k 0 { ^ @ ?C { T ( fresh ) } } {} ^ @ ?C { T c } }

@ use i k → i {
    : ~ C c ( fresh )
    : String e ( vec_at [String] . c v 0 )
    ?? ( step c k ) { T n → { = c n } F → {} }
    ^ ( string_len e )
}

@ main → i { ( nurl_println_int ( use 1 ) ) ^ 0 }
