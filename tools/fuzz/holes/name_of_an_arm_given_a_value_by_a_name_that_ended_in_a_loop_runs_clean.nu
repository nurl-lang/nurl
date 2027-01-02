// name_of_an_arm_given_a_value_by_a_name_that_ended_in_a_loop_runs_clean: a name of an arm is assigned from one made in a loop or a branch inside the arm
// Where the value came from was forgotten with the name that gave it, and what the arm had bound was released by no one
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: a name that outlives another keeps what that one was made of
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

// Each value has a bit of its own: one release too many cannot make up for one too few. A
// value of zeros, which nobody made, has none.
: ~ i g_next 1
: ~ i g_gone 0
: ~ i g_twice 0
: ~ i g_bad 0
: ~ i g_sum 0

@ born → i { : i b g_next = g_next * g_next 2 ^ b }

@ over i b → v { ? | == b 0 != 0 & g_gone b { = g_twice + g_twice 1 } {} = g_gone | g_gone b }

@ keep i x → v { = g_sum + g_sum x }

@ settle s name → v {
    ? | != g_twice 0 != g_gone - g_next 1 { ( nurl_eprintln ( nurl_str_cat `released twice, or never: ` name ) ) = g_bad 1 } {}
    = g_next 1
    = g_gone 0
    = g_twice 0
}

: H { i n i bit String s }

% Drop H { @ drop H h → v { ( over . h bit ) } }

@ mk i n → H { ^ @ H { n ( born ) ( string_from `a text that is long enough` ) } }

@ id [A] A x → A { ^ x }

@ f1 H p H r i c → H { ^ ? > c 0 { : H j ( mk 3 ) : ~ H a p : ~ i q 0 ~ < q 3 { : H t ( mk 4 ) = a t = q + q 1 } a } p }

@ f2 H p H r i c → H { ^ ? > c 0 { : H j ( mk 3 ) : ~ H a p : ~ i q 0 ~ < q 3 { : H t ( id [H] r ) : H u t = a u = q + q 1 } a } p }

@ f3 H p H r i c → H { ^ ? > c 0 { : H j ( mk 3 ) : ~ H a p : ~ H b r : ~ i q 0 ~ < q 2 { : H t a { : H u b = a u } = b t = q + q 1 } a } p }

@ f4 H p H r i c → H { ^ ? > c 0 { : H j ( mk 3 ) : ~ H a p ? > c 1 { : H t r = a t } {} a } p }

@ f5 H p H r i c → H { ^ ? > c 0 { : H j ( mk 3 ) : ~ H a p : ~ i q 0 ~ < q 3 { : ~ H t a = t r = a t = q + q 1 } a } p }

@ f6 H p H r i c → H { ^ ? > c 0 { : H j ( mk 3 ) : ~ H a p : ~ i q 0 ~ < q 3 { : ~ H t a = t ( mk 4 ) = a t = q + q 1 } a } p }

@ f7 H p H r i c → H { ^ ? > c 0 { : H j ( mk 3 ) : ~ H a p : ~ H b r : ~ i q 0 ~ < q 3 { : H t a = a b = b t = q + q 1 } a } p }
// loopown
@ c1 i k → v { { : H l ( mk 7 ) : H m ( mk 8 ) { : H z ( f1 l m k ) ( keep . z n ) } { : H z ( f1 m l k ) ( keep . z n ) } } }
// loopid
@ c2 i k → v { { : H l ( mk 7 ) : H m ( mk 8 ) { : H z ( f2 l m k ) ( keep . z n ) } { : H z ( f2 m l k ) ( keep . z n ) } } }
// nest
@ c3 i k → v { { : H l ( mk 7 ) : H m ( mk 8 ) { : H z ( f3 l m k ) ( keep . z n ) } { : H z ( f3 m l k ) ( keep . z n ) } } }
// inarm
@ c4 i k → v { { : H l ( mk 7 ) : H m ( mk 8 ) { : H z ( f4 l m k ) ( keep . z n ) } { : H z ( f4 m l k ) ( keep . z n ) } } }
// mutin
@ c5 i k → v { { : H l ( mk 7 ) : H m ( mk 8 ) { : H z ( f5 l m k ) ( keep . z n ) } { : H z ( f5 m l k ) ( keep . z n ) } } }
// mutown
@ c6 i k → v { { : H l ( mk 7 ) : H m ( mk 8 ) { : H z ( f6 l m k ) ( keep . z n ) } { : H z ( f6 m l k ) ( keep . z n ) } } }
// loop
@ c7 i k → v { { : H l ( mk 7 ) : H m ( mk 8 ) { : H z ( f7 l m k ) ( keep . z n ) } { : H z ( f7 m l k ) ( keep . z n ) } } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ? < k 3 { ( c1 k ) ( settle `loopown` ) } {}
        ? < k 3 { ( c2 k ) ( settle `loopid` ) } {}
        ? < k 3 { ( c3 k ) ( settle `nest` ) } {}
        ? < k 3 { ( c4 k ) ( settle `inarm` ) } {}
        ? < k 3 { ( c5 k ) ( settle `mutin` ) } {}
        ? < k 3 { ( c6 k ) ( settle `mutown` ) } {}
        ? < k 3 { ( c7 k ) ( settle `loop` ) } {}
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
