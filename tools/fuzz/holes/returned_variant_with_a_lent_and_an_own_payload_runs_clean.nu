// returned_variant_with_a_lent_and_an_own_payload_runs_clean: `^ @ E { Two ( id p ) ( mk ) }`: the function answered "lent", and the payload it had made leaked; so did a part of a parameter, a second name of one and what a join picks, in either place, and beside a struct the variant keeps in a box.
// A variant with a payload of its own owns them all, as a struct does: the lent ones are copied, and the caller's go on. One with nothing of its own lends them all.
// map: §7.6 | A2 | runs-clean | - | AGORA-1707
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { ( Vec i ) a ( Vec i ) b }

: | E { Two ( Vec i ) ( Vec i ) Three ( Vec i ) ( Vec i ) ( Vec i ) Box P ( Vec i ) None }

@ mk → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 1 ) ^ v }

@ id ( Vec i ) a → ( Vec i ) { ^ a }

@ through ( Vec i ) p → E { ^ @ E { Two ( id p ) ( mk ) } }

@ part P x → E { ^ @ E { Two ( mk ) . x a } }

@ second ( Vec i ) p → E { : ( Vec i ) r p ^ @ E { Two r ( mk ) } }

@ picked b c ( Vec i ) p P x → E { ^ @ E { Two ? c p . x b ( mk ) } }

@ three P x ( Vec i ) p → E { ^ @ E { Three . x a ( mk ) ( id p ) } }

@ boxed P x ( Vec i ) p → E { ^ @ E { Box x ( id p ) } }

@ opt P x → ?E { ^ @ ?E { T @ E { Two . x a ( mk ) } } }

@ lends P x ( Vec i ) p → E { ^ @ E { Two . x a ( id p ) } }

@ push E e → v {
    ?? e {
        Two a b → { ( vec_push [i] a 1 ) ( vec_push [i] b 1 ) }
        Three a b c → { ( vec_push [i] a 1 ) ( vec_push [i] b 1 ) ( vec_push [i] c 1 ) }
        Box q b → { ( vec_push [i] . q a 1 ) ( vec_push [i] b 1 ) }
        None → {}
    }
}

@ main → i {
    : P x @ P { ( mk ) ( mk ) }
    : ( Vec i ) p ( mk )
    ( push ( through p ) )
    ( push ( part x ) )
    ( push ( second p ) )
    ( push ( picked T p x ) )
    ( push ( picked F p x ) )
    ( push ( three x p ) )
    ( push ( boxed x p ) )
    ?? ( opt x ) { T e → { ( push e ) } F → {} }
    // (what was only copied is as it was)
    ( nurl_println_int + + ( vec_len [i] p ) * 10 ( vec_len [i] . x a ) * 100 ( vec_len [i] . x b ) )
    ( push ( lends x p ) )
    ( nurl_println_int + + ( vec_len [i] p ) * 10 ( vec_len [i] . x a ) * 100 ( vec_len [i] . x b ) )
    ^ 0
}
