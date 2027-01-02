// matched_value_released_by_an_arm_whose_value_has_a_name_runs_clean: an arm's value named in the arm, and made of what was there before it
// What a name of the arm was made of was not known where the arm ended, and what the arm had bound was released by no one
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: what an arm bound ends with it where its value comes from outside, by whatever name
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

// Each value has a bit of its own, so that one release too many cannot make up for one too few.
: ~ i g_next 1
: ~ i g_gone 0
: ~ i g_twice 0

: H { i n i bit String s }

% Drop H { @ drop H h → v {
        ? != 0 & g_gone . h bit { = g_twice + g_twice 1 } {}
        = g_gone | g_gone . h bit
    } }

@ mk i n → H {
    : i b g_next
    = g_next * g_next 2
    ^ @ H { n b ( string_from `a text that is long enough` ) }
}

@ id [A] A x → A { ^ x }

: B { H f }

@ mb H a → B { ^ @ B { a } }

@ call H p i k → H { ^ ?? @ ?B { T @ B { ( mk 3 ) } } { T w → { : H y ( id [H] p ) ( id [H] y ) } F → p } }

@ twice H p i k → H { ^ ? > k 0 { : H j ( mk 3 ) : H y ( id [H] p ) : H z ( id [H] y ) ( id [H] z ) } p }

@ name H p i k → H { ^ ? > k 0 { : H j ( mk 3 ) : H y p y } p }

@ lit H p i k → B { ^ ? > k 0 { : H j ( mk 3 ) : B l ( id [B] @ B { p } ) l } @ B { p } }

@ nest H p i k → B { ^ ? > k 0 { : H j ( mk 3 ) : B l ( id [B] ( mb p ) ) ( id [B] l ) } @ B { p } }

@ choice H p i k → H { ^ ? > k 0 { : H j ( mk 3 ) : H y ? > k 1 ( mk 4 ) p y } p }

@ main → i {
    : ~ i sum 0
    : H l ( mk 5 )
    : ~ i k 0
    ~ < k 3 {
        = sum + sum . ( call l k ) n
        = sum + sum . ( call ( mk 6 ) k ) n
        = sum + sum . ( twice l k ) n
        = sum + sum . ( name l k ) n
        { : B y ( lit l k ) = sum + sum . . y f n }
        { : B y ( lit ( mk 7 ) k ) = sum + sum . . y f n }
        { : B y ( nest l k ) = sum + sum . . y f n }
        = sum + sum . ( choice l k ) n
        = k + k 1
    }
    { : H z l = sum + sum . z n }
    ( nurl_println_int sum )
    ? | != g_twice 0 != g_gone - g_next 1 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
