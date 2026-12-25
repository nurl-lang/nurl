// payload_of_an_enum_renamed_in_an_arm_of_a_join_and_read_after_it_runs_clean: `?? q { V a → { : ( Vec i ) z ? c { : ( Vec i ) t a t } ( mk 2 ) ( eat z ) … a … } }`: the arm took the payload out of the enum under its second name `t`, `z` gave it away, and `a` read what `eat` had released. The same where a closure gives `z` away, and for a slice.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1871
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | EV { V ( Vec i ) W i }

: | ES { X [i Y i }

@ mkv i n → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ v
}

@ mks i n → [i { ^ [i | n 7] }

@ eatv sink ( Vec i ) x → i { ^ ( vec_at [i] x 0 ) }

@ eats sink [i x → i { : i k 0 ^ . x k }

@ of_vec b c → i {
    : EV q @ EV { V ( mkv 1 ) }
    ^ ?? q {
        V a → {
            : ( Vec i ) z ? c { : ( Vec i ) t a t } ( mkv 2 )
            : i r ( eatv z )
            : ( Vec i ) y ? c { ? c { : ( Vec i ) t a : ( Vec i ) u t u } ( mkv 3 ) } ( mkv 2 )
            : ( @ i ) g \ → i { ^ ( eatv y ) }
            + + r ( g ) ( vec_at [i] a 0 )
        }
        W n → n
    }
}

@ of_slice b c → i {
    : ES q @ ES { X ( mks 1 ) }
    ^ ?? q {
        X a → {
            : [i z ? c a ( mks 2 )
            : ( @ i ) g \ → i { ^ ( eats z ) }
            : i r ( g )
            : [i y ? c { : [i t a t } ( mks 2 )
            : i k 0
            + + r ( eats y ) . a k
        }
        Y n → n
    }
}

@ main → i {
    : i n + + ( of_vec T ) ( of_vec F ) + ( of_slice T ) ( of_slice F )
    ? != n 16 { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` ( nurl_str_int n ) ) ) } {}
    ^ 0
}
