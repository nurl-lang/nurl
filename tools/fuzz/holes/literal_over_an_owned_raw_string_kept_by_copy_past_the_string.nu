// literal_over_an_owned_raw_string_kept_by_copy_past_the_string: a function puts a copy of its option parameter into an Rc's payload; the option was a literal over a local that owns a raw string, which ends before the Rc is read. A copy of a raw string is its address, so the payload views the local's buffer.
// The twin of literal_over_a_local_kept_by_copy_in_an_rc_payload_runs_clean, whose parts have copies of their own.
// map: §2.13 | A2 | rejected | - | AGORA-1798: a copy of a raw string a literal names is still the binding's
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: N { ? s up i n }

@ set_up ( Rc N ) t ? s m → v {
    : ~ N x ( rc_take [N] t )
    = . x up m
    ( rc_restore [N] t x )
}

@ main → i {
    : ( Rc N ) t ( rc_new [N] @ N { @ ?s { F } 1 } )
    {
        : s c ( nurl_str_cat `one text long enough ` `and another long enough` )
        ( set_up t @ ?s { T c } )
    }
    : N x ( rc_get [N] t )
    ?? . x up {
        T v → { ( nurl_println v ) }
        F → {}
    }
    ^ 0
}
