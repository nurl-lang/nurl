// payload_of_a_second_name_of_an_enum_parameter_handed_back_runs_clean: a match's payload is
// handed back out of a second name of a parameter, an enum with no copy. The
// caller keeps the enum, so what it is given is a lend.
// map: §2.2, §7.6 | A2 | runs-clean | - | an enum's parameter had an owner slot of its own; registered as any other, its second name says by its flag whether it owns (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: | E { V H W i }

@ mke i n → E { ^ @ E { V ( mk n ) } }

@ seee E e → i { ^ ?? e { V h → ( see h ) W n → n } }

@ handed_back E p H y → H {
    : E b p
    ?? b {
        V a → { ^ a }
        W n → {}
    }
    ^ y
}

@ from_an_arm E p H y b c → H {
    : E b p
    ?? b {
        V a → { ^ ? c a y }
        W n → {}
    }
    ^ y
}

@ main → i {
    {
        : E o ( mke 1 )
        : H y ( mk 2 )
        ( check == ( see ( handed_back o y ) ) 1 `the payload` )
        ( check == ( see ( from_an_arm o y T ) ) 1 `an arm's, the payload` )
        ( check == ( see ( from_an_arm o y F ) ) 2 `an arm's, the other` )
        ( check == ( see ( handed_back @ E { W 3 } y ) ) 2 `the other parameter` )
        ( check == ( seee o ) 1 `the caller's enum, read after` )
        ( check == ( see y ) 2 `the caller's value, read after` )
    }
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
