// temporary_handed_on_by_a_name_that_ended_in_a_block_runs_clean: a temporary with a destructor and no copy is handed back by a name that ended in a block or an arm, beside a fresh value, or beside another temporary
// The caller released the temporary before it read the result, as no table said that the callee lends it (AGORA-2263); the last two were refused (AGORA-2239)
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: whether a temporary goes on with the result is the engine's to say, whatever name it went by
$ `stdlib/core/io.nu`

: ~ i g_gone 0

: H { i n }

% Drop H { @ drop H h → v { = g_gone + * g_gone 10 . h n } }

: B { H f }

: P { B p B q }

@ mk i n → H { ^ @ H { n } }

@ id [A] A x → A { ^ x }

@ maybe H a i k → ?H { ^ ? > k 2 @ ?H { T a } @ ?H { T ( mk 7 ) } }

@ deep H a i k → ?H { ^ ( maybe ( id [H] { : H z a z } ) k ) }

@ named H a i k → H { : H z a ^ ? > k 2 ? > k 5 a z ( mk 7 ) }

@ inlit H a i k → B { : H z a ^ @ B { ? > k 2 a z } }

@ both B a B b → P { ^ ( id [P] ( id [P] @ P { b a } ) ) }

@ rdO ? H x → i { ^ ?? x { T h → . h n F → 0 } }

@ rdP P x → i { ^ + * 10 . . . x p f n . . . x q f n }

@ want s what i got i gone → v {
    ? && == got / gone 100 == g_gone % gone 100 {} {
        ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what )
        ( nurl_exit 1 )
    }
    = g_gone 0
}

@ main → i {
    : ~ i r 0
    { : ?H y ( deep ( mk 5 ) 3 ) = r + * 100 g_gone ( rdO y ) }
    ( want `a temporary through a block, a call and an option` r 505 )
    { : ?H y ( deep ( mk 5 ) 1 ) = r + * 100 g_gone ( rdO y ) }
    ( want `a fresh value beside it` r 50757 )
    { : H y ( named ( mk 5 ) 3 ) = r + * 100 g_gone . y n }
    ( want `a second name in an arm` r 505 )
    { : B y ( inlit ( mk 5 ) 3 ) = r + * 100 g_gone . . y f n }
    ( want `a name or the parameter in a literal` r 505 )
    { : P y ( both @ B { ( mk 1 ) } @ B { ( mk 2 ) } ) = r + * 100 g_gone ( rdP y ) }
    ( want `two temporaries in one result` r 2121 )
    ^ 0
}
