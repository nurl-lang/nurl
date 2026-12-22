// join_arm_ownership.nu — who owns what a `?` / `??` yields, arm by arm
// (docs/MEMORY.md §2.2, §7.6): the binding an arm selects moves, a value
// that reads a binding of the arm is copied, and what the arm binds is
// released where the arm ends. `Loud` says when it is dropped.
$ `stdlib/core/string.nu`

: Loud { String name }

% Drop Loud { @ drop Loud self → v { ( nurl_print `  drop ` ) ( nurl_println ( string_data . self name ) ) } }

: Box { ? String o i n }

@ loud s x → Loud { ^ @ Loud { ( string_from x ) } }

@ opt s x → ?String { ^ @ ?String { T ( string_from x ) } }

@ say Loud l → v { ( nurl_print `  has ` ) ( nurl_println ( string_data . l name ) ) }

@ say_opt ? String o → v {
    ?? o {
        T w → { ( nurl_print `  has ` ) ( nurl_println ( string_data w ) ) }
        F → { ( nurl_println `  has none` ) }
    }
}

@ made i n → ?!String i {
    ? == n 0 { ^ @ ?!String i { F } } {}
    ? == n 1 { ^ @ ?!String i { T @ !String i { F 7 } } } {}
    ^ @ ?!String i { T @ !String i { T ( string_from `made` ) } }
}

// The arm's own binding goes with the arm; `x` moves into `keep`.
@ outer_binding b c → v {
    : Loud x ( loud `x` )
    : Loud y ( loud `y` )
    : Loud keep ? c { : Loud mine ( loud `mine` ) ( say mine ) x } y
    ( say keep )
    ( nurl_println `  end` )
}

// The join an arm ends in: one arm the arm's own, one arm outer.
@ inner_join b c b d → v {
    : Loud x ( loud `x` )
    : Loud y ( loud `y` )
    : Loud keep ? c ? d { : Loud mine ( loud `mine` ) x } y ( loud `new` )
    ( say keep )
    ( nurl_println `  end` )
}

@ assigned b c → v {
    : ?String x ( opt `x` )
    : ?String y ( opt `y` )
    : ~ ? String keep ( opt `old` )
    = keep ? c x y
    ( say_opt keep )
}

@ field_and_binding b c b d → v {
    : Box b @ Box { ( opt `field` ) 1 }
    : ?String x ( opt `x` )
    : ?String y ( opt `y` )
    : ?String keep ? c ? d . b o x y
    ( say_opt keep )
    ( say_opt . b o )
}

@ in_a_loop → v {
    : Loud x ( loud `x` )
    : ~ i j 0
    ~ < j 3 {
        : Loud keep ? == j 1 { : Loud mine ( loud `mine` ) x } ( loud `round` )
        ( say keep )
        = j + j 1
    }
    ( nurl_println `  end` )
}

@ nested_result i n → v {
    : ?!String i o ( made n )
    : !String i r ?? o { T h → h F → @ !String i { F 1 } }
    ?? r {
        T w → { ( nurl_print `  ok ` ) ( nurl_println ( string_data w ) ) }
        F e → { ( nurl_print `  err ` ) ( nurl_println ( nurl_str_int e ) ) }
    }
}

@ main → i {
    ( nurl_println `outer_binding T` ) ( outer_binding T )
    ( nurl_println `outer_binding F` ) ( outer_binding F )
    ( nurl_println `inner_join T T` ) ( inner_join T T )
    ( nurl_println `inner_join T F` ) ( inner_join T F )
    ( nurl_println `inner_join F T` ) ( inner_join F T )
    ( nurl_println `assigned` ) ( assigned T ) ( assigned F )
    ( nurl_println `field_and_binding` )
    ( field_and_binding T T ) ( field_and_binding T F ) ( field_and_binding F T )
    ( nurl_println `in_a_loop` ) ( in_a_loop )
    ( nurl_println `nested_result` ) ( nested_result 0 ) ( nested_result 1 ) ( nested_result 2 )
    ^ 0
}
