// payloads_of_two_options_under_one_name_told_by_no_address_runs_clean: the same
// for a type whose destructor runs on a number: what the name holds cannot be
// told from the value, only from the arm that ran (AGORA-1510).
// map: §2.2, §7.6 | A2 | runs-clean | - | …told by the arm that ran: the value has no address to tell it by
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: N { i n }

% Drop N { @ drop sink N h → v { = g_live - g_live 1 } }

@ mkn i n → N { = g_live + g_live 1 ^ @ N { n } }

@ mko i n → ?N { ^ @ ?N { T ( mkn n ) } }

@ eat sink N x → i { ^ . x n }

@ f b c → i {
    : ?N o ( mko 1 )
    : ?N p ( mko 2 )
    ?? o { T x → { ?? p { T w → { : N z ? c w x : N y z ^ ( eat y ) } F → { ^ 0 } } } F → { ^ 0 } }
}

// (every N made is dropped once: none is left, and none too many)
@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ? != g_live 0 { ( nurl_eprint `probe check failed: a value was dropped twice, or never\n` ) ^ 1 } {}
    ^ 0
}
