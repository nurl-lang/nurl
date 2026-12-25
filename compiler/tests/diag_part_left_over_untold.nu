// diag_part_left_over_untold.nu — a part left over behind a value
// (diag_part_left_over.nu) where the line alone does not tell which operator
// is short: the message says what to look for.

@ behind_a_closure → ( @ i i ) { ^ \ i x → i { ^ x } 7 }

@ ok i x → !b i { ^ @ !b i { T > x 0 } }

@ behind_a_try i x → !i i {
    ? \ ( ok x ) 1 2 {
        ( nurl_println_int x )
    }
    ^ @ !i i { T x }
}

@ arm_of_a_statement b c → i {
    ? c {
        5
    } {}
    ^ 0
}

@ main → i { ^ 0 }
