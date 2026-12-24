// packages/psql/tests/login_test.nu — the client's half of a login, without a
// server: which mechanism it takes, the messages of SCRAM byte for byte, and
// the passwords that are one and the same (SASLprep).

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `src/saslprep.nu`
$ `src/scram.nu`

: ~ i g_fail 0

@ ok s name b cond → v {
    ? cond { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print name ) ( nurl_print `\n` )
}

@ is s got s want → b {
    ? != 0 ( nurl_str_eq got want ) { ^ T } {}
    ( nurl_print `  got ` ) ( nurl_print got ) ( nurl_print `\n` )
    ^ F
}

// The server's list: names divided by a bar, as it sends them.
@ offer s names → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ( Slice u ) t ( slice_of_str names )
    : ~ i k 0
    ~ < k ( slice_len [u] t ) {
        : i c ( slice_byte t k )
        ( vec_push [u] out # u ? == c 124 0 c )
        = k + k 1
    }
    ^ out
}

@ hash b some → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i k 1
    ~ & some <= k 32 { ( vec_push [u] out # u k ) = k + k 1 }
    ^ out
}

@ chosen s names b can b must → String {
    : ( Vec u ) list ( offer names )
    ^ ?? ( pg_scram_choose ( slice_from_vec [u] list ) ( hash can ) must ) {
        T x → {
            : String out ( string_from . x mechanism )
            ( string_push_char out 32 )
            ( string_push_str out . x header )
            ^ out
        }
        F → ( string_from `none` )
    }
}

@ choice s name s names b can b must s want → v {
    : String got ( chosen names can must )
    ( ok name ( is ( string_data got ) want ) )
}

: s NONCE `rOprNGfwEbeRWgbNEkqO`

: s SERVER `r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096`

@ answer b can s server → ?PgProof {
    : ( Vec u ) list ( offer `SCRAM-SHA-256-PLUS|SCRAM-SHA-256||` )
    : PgScram x ?? ( pg_scram_choose ( slice_from_vec [u] list ) ( hash can ) F ) { T x → x F → { ^ @ ?PgProof { F } } }
    ^ ( pg_scram_final x ( string_from `pencil` ) NONCE ( string_from server ) )
}

@ proves s name b can s message s expected → v {
    ( ok name ?? ( answer can SERVER ) { T p → & ( is ( string_data . p message ) message ) ( is ( string_data . p expected ) expected ) F → F } )
}

@ refuses s name s server → v { ( ok name ?? ( answer F server ) { T _ → F F → T } ) }

@ same s name s typed s want → v {
    : String got ( _pg_saslprep typed )
    ( ok name ( is ( string_data got ) want ) )
}

@ main → i {
    ( choice `both offered, TLS: bound` `SCRAM-SHA-256-PLUS|SCRAM-SHA-256||` T F `SCRAM-SHA-256-PLUS p=tls-server-end-point,,` )
    ( choice `both offered, nothing to bind to` `SCRAM-SHA-256-PLUS|SCRAM-SHA-256||` F F `SCRAM-SHA-256 n,,` )
    ( choice `TLS, and only the plain one offered: said` `SCRAM-SHA-256||` T F `SCRAM-SHA-256 y,,` )
    ( choice `…and a bound one is a must` `SCRAM-SHA-256||` T T `none` )
    ( choice `a must, and nothing to bind to` `SCRAM-SHA-256-PLUS|SCRAM-SHA-256||` F T `none` )
    ( choice `others offered` `SCRAM-SHA-1|OAUTHBEARER||` T F `none` )
    ( choice `one offered after the end of the list` `SCRAM-SHA-1||SCRAM-SHA-256||` F F `none` )
    ( choice `a name cut short` `SCRAM-SHA-256` F F `none` )
    ( choice `nothing offered` `` F F `none` )

    ( proves `the proof, not bound` F `c=biws,r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,p=qvT2SWdEH5Q06albL+hjSYuUhCG7VndFyzIb7CK4n9k=` `v=3HO6Qt1M4MKJrmlKaoOqLAI0/0TV0HZe7J9H3MBtSOg=` )
    ( proves `the proof, bound to a certificate` T `c=cD10bHMtc2VydmVyLWVuZC1wb2ludCwsAQIDBAUGBwgJCgsMDQ4PEBESExQVFhcYGRobHB0eHyA=,r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,p=B5y3xIvUS6s+XPxKo+ZJuRFtUTjPnGlWGX1ywUfjr5s=` `v=Qem1GZPcMVLbL2eAbz/YKgf1ImvuTZosYG04LMBa/wU=` )
    ( refuses `a nonce of another login` `r=xOprNGfwEbeRWgbNEkqOmore,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096` )
    ( refuses `a nonce with nothing of the server's` `r=rOprNGfwEbeRWgbNEkqO,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096` )
    ( refuses `no salt` `r=rOprNGfwEbeRWgbNEkqOmore,s=,i=4096` )
    ( refuses `no rounds` `r=rOprNGfwEbeRWgbNEkqOmore,s=W22ZaJ0SNY7soEsUEjb6gQ==` )
    ( refuses `0 rounds` `r=rOprNGfwEbeRWgbNEkqOmore,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=0` )
    ( refuses `rounds that would take hours` `r=rOprNGfwEbeRWgbNEkqOmore,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=2147483647` )
    ( refuses `rounds past 64 bits` `r=rOprNGfwEbeRWgbNEkqOmore,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=18446744073709555712` )
    ( refuses `a demand this client does not know` `m=x,r=rOprNGfwEbeRWgbNEkqOmore,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096` )
    ( refuses `nothing` `` )

    ( same `ASCII as it is` `p4ss word` `p4ss word` )
    ( same `a soft hyphen is nothing` `I­X` `IX` )
    ( same `a feminine ordinal is an a` `ª` `a` )
    ( same `a Roman nine is IX` `Ⅸ` `IX` )
    ( same `an accent of its own is that of the letter` `été` `été` )
    ( same `a wide space is a space` `a　b` `a b` )
    ( same `right to left` `شب` `شب` )
    ( same `both ways at once: as typed` `ªشb` `ªشb` )
    ( same `right to left that ends with a digit: as typed` `ا1ª1` `ا1ª1` )
    ( same `a character newer than the standard: as typed` `ª🦄` `ª🦄` )
    ( same `nothing left of it: as typed` `­` `­` )
    ? > g_fail 0 { ( nurl_print `FAILED\n` ) ^ 1 } {}
    ( nurl_print `all passed\n` )
    ^ 0
}
