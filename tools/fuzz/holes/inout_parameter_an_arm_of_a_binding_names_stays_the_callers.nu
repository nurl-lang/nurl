// inout_parameter_an_arm_of_a_binding_names_stays_the_callers: `: N e ? c z ( mk )`, z an `inout` parameter whose type has a `% Drop`: the caller's value was released at the end of `e`.
// map: §2.4 | A2 | runs-clean | - | AGORA-1692: what an `inout` parameter holds is its caller's, also as an arm's value
$ `stdlib/core/string.nu`

: N { String s i n }

% Drop N { @ drop N x → v { ( nurl_println_int . x n ) } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ ( string_len . x s ) }

@ f b c inout N z → i { : N e ? c z ( mk 2 ) ^ ( look e ) }

@ main → i {
    : ~ N z ( mk 1 )
    : i a ( f T z )
    ^ ? > + a ( look z ) 0 0 1
}
