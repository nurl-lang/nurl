// match_statement_leaves_arms_out.nu — a `??` over an integer or a `b` that is a
// statement, or whose value has every arm, may stay as it is. (AGORA-1769)

@ say i n → v {
    ?? n {
        1 → ( nurl_println `one` )
        2 → { ( nurl_println `two` ) }
    }
}

@ early i n → i {
    ?? n { 1 → ^ 5 }
    ^ 6
}

@ pick b yes → i { ^ ?? yes { T → 1 F → 2 } }

@ main → i {
    ( say 1 )
    ( say 3 )
    ?? F { T → ( nurl_println `never` ) }
    ( nurl_println_int ( early 1 ) )
    ( nurl_println_int ( early 2 ) )
    ( nurl_println_int ( pick F ) )
    ^ 0
}
