// enum_parameter_assigned_over_an_owner_runs_clean: `= z p`, `p` a parameter whose
// type is an enum with no copy, and `z` an owner. What `z` held is released, as it
// is for a struct.
// map: §2.2, §7.6 | A2 | runs-clean | - | what `z` held was kept back and leaked, in v0.105.0 too (AGORA-1503)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_live 0

: H { i n String t }

% Drop H { @ drop sink H h → v { = g_live - g_live . h n } }

@ mk i n → H { = g_live + g_live n ^ @ H { n ( string_from `a text that is long enough for the heap` ) } }

@ see H h → i { ^ + . h n - ( string_len . h t ) 39 }

@ eat sink H h → i { ^ ( see h ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

: | G { Full H Bare i }

@ mkg i n → G { ^ @ G { Full ( mk n ) } }

@ seeg G x → i { ^ ?? x { Full h → ( see h ) Bare n → n } }

@ same G x → G { ^ x }

@ over G p → i { : ~ G z ( mkg 7 ) = z p ^ ( seeg z ) }

@ over_through_calls G p → i { : G b p : ~ G z ( mkg 7 ) = z ( same ( same b ) ) ^ ( seeg z ) }

@ over_twice G p → i { : ~ G z ( mkg 7 ) = z p : i r ( seeg z ) = z ( mkg 8 ) ^ + * 10 r ( seeg z ) }

@ main → i {
    {
        : G p ( mkg 1 )
        ( check == ( over p ) 1 `by name` )
        ( check == ( over_through_calls p ) 1 `through two calls` )
        ( check == ( over_twice p ) 18 `and given another` )
        ( check == ( seeg p ) 1 `the caller's own` )
    }
    ( check == g_live 0 `every destructor ran once` )
    ^ 0
}
