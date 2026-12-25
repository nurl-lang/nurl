// enum_given_a_payload_by_name_releases_its_old_value_runs_clean: `: ~ G v
// ( mk 9 )  = v a  ^ v`, a a payload of a parameter, G an enum with no copy:
// what v held before was released by nobody. A struct in its place was right
// (AGORA-1844).
// map: §7.6 | A2 | runs-clean | - | a store releases the value it replaces

: H { i n }

: ~ i g_gone 0

% Drop H { @ drop sink H h → v { = g_gone + g_gone . h n } }

: | G { Full H Bare i }

: | EN { V G W i }

@ mk i n → G { ^ @ G { Full @ H { n } } }

@ us G x → i { ^ ?? x { Full h → . h n Bare k → k } }

@ f EN q → G { ?? q { V a → { : ~ G v ( mk 9 ) = v a ^ v } W k → { ^ ( mk 4 ) } } ^ ( mk 5 ) }

@ once → i { : EN p @ EN { V ( mk 1 ) } : G z ( f p ) ^ ( us z ) }

// (9 goes at the store, 1 with p.)
@ main → i {
    : i n ( once )
    ? && == n 1 == g_gone 10 {} { ( nurl_eprintln `probe check failed: the old value was not released` ) ^ 1 }
    ^ 0
}
