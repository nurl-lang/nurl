// names_assigned_to_one_another_in_an_arm_run_clean: two names swapped in an arm, or a name given itself
// Each name is made of the other: what the arm bound beside them was released by no one
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: what an arm bound ends with it where its value comes from outside, by names made of one another too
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

@ swap H p H r i k → H { ^ ? > k 0 { : H j ( mk 3 ) : ~ H a p : ~ H b r : H t a = a b = b t a } p }

@ single H p H r i k → H { ^ ? > k 0 { : H j ( mk 3 ) : ~ H a p : ~ H b a = a b a } p }

@ self H p H r i k → H { ^ ? > k 0 { : H j ( mk 3 ) : ~ H a p = a ( id [H] a ) a } p }

@ three H p H r i k → H { ^ ? > k 0 { : H j ( mk 3 ) : ~ H a p : ~ H b r : ~ H d p = a b = b d = d a a } p }

@ through H p H r i k → H { ^ ? > k 0 { : H j ( mk 3 ) : ~ H a p : ~ H b r : H t ( id [H] a ) = a ( id [H] b ) = b ( id [H] t ) ( id [H] a ) } p }

@ owned H p H r i k → H { ^ ? > k 0 { : H j ( mk 3 ) : ~ H a p : ~ H b ( mk 4 ) = b a = a b a } p }

@ choice H p H r i k → H { ^ ? > k 0 { : H j ( mk 3 ) : ~ H a p : ~ H b r : H t a : H w b = a ? > k 1 w t = b t ( id [H] a ) } p }

@ main → i {
    : ~ i sum 0
    : H l ( mk 5 )
    : H m ( mk 6 )
    : ~ i k 0
    ~ < k 3 {
        = sum + sum . ( swap l m k ) n
        = sum + sum . ( single l m k ) n
        = sum + sum . ( self l m k ) n
        = sum + sum . ( three l m k ) n
        = sum + sum . ( through l m k ) n
        = sum + sum . ( owned l m k ) n
        = sum + sum . ( choice l m k ) n
        = k + k 1
    }
    { : H z l = sum + sum . z n }
    { : H z m = sum + sum . z n }
    ( nurl_println_int sum )
    ? | != g_twice 0 != g_gone - g_next 1 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
