// literal_at_the_end_of_a_block_given_to_a_call_that_panics_runs_clean: a block, an arm or a match that ends in a literal is an argument, and a later argument panics
// What the literal names had given its value up, and the literal was nobody's yet
// map: §7.2 | B | runs-clean | - | AGORA-2274: an argument is the caller's until the call is made, a literal a block ends in too
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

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

: P { H p H q }

@ two1 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

: B { H f }

@ boom i k → H { ? > k 1 { ( panic `x` ) } {} ^ ( mk 9 ) }

: ~ i g_kk 0

@ two1 [A] A x i z → A { ^ x }

@ obs [A] A x i z → i { ^ z }

@ mkb i n → B { ^ @ B { ( mk n ) } }

@ sk2 sink B x i z → i { ^ 1 }

@ id3 H x i z i w → H { ^ x }

@ two4 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two4 [A] A x i z → A { ^ x }

@ two7 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two7 [A] A x i z → A { ^ x }

@ two10 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two10 [A] A x i z → A { ^ x }

@ two13 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two13 [A] A x i z → A { ^ x }

@ two16 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two16 [A] A x i z → A { ^ x }

@ two19 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two19 [A] A x i z → A { ^ x }

@ two22 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two22 [A] A x i z → A { ^ x }

@ two25 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two25 [A] A x i z → A { ^ x }

@ two28 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two28 [A] A x i z → A { ^ x }

@ two31 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two31 [A] A x i z → A { ^ x }

@ two34 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two34 [A] A x i z → A { ^ x }

@ two37 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two37 [A] A x i z → A { ^ x }

@ two40 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two40 [A] A x i z → A { ^ x }

@ two43 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two43 [A] A x i z → A { ^ x }

@ two46 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two46 [A] A x i z → A { ^ x }
// lit-l/go
@ c1 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two1 [B] { : i e 3 @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-l/ob
@ c2 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { : i e 3 @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-l/sk
@ c3 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { : i e 3 @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-mk/go
@ c4 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two4 [B] { : i e 3 @ B { ( mk 3 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-mk/ob
@ c5 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { : i e 3 @ B { ( mk 3 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-mk/sk
@ c6 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { : i e 3 @ B { ( mk 3 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-in/go
@ c7 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two7 [B] { : H z ( mk 3 ) @ B { z } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-in/ob
@ c8 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { : H z ( mk 3 ) @ B { z } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit-in/sk
@ c9 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { : H z ( mk 3 ) @ B { z } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// nm/go
@ c10 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two10 [B] { : B z @ B { ( mk 3 ) } z } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// nm/ob
@ c11 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { : B z @ B { ( mk 3 ) } z } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// nm/sk
@ c12 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { : B z @ B { ( mk 3 ) } z } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// call/go
@ c13 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two13 [B] { : i e 3 ( mkb 3 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// call/ob
@ c14 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { : i e 3 ( mkb 3 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// call/sk
@ c15 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { : i e 3 ( mkb 3 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// bare/go
@ c16 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two16 [B] { @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// bare/ob
@ c17 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// bare/sk
@ c18 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-l/go
@ c19 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two19 [B] ? > k 0 @ B { l } @ B { ( mk 4 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-l/ob
@ c20 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] ? > k 0 @ B { l } @ B { ( mk 4 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-l/sk
@ c21 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 ? > k 0 @ B { l } @ B { ( mk 4 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-mk/go
@ c22 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two22 [B] ? > k 0 @ B { ( mk 3 ) } @ B { ( mk 4 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-mk/ob
@ c23 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] ? > k 0 @ B { ( mk 3 ) } @ B { ( mk 4 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-mk/sk
@ c24 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 ? > k 0 @ B { ( mk 3 ) } @ B { ( mk 4 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-call/go
@ c25 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two25 [B] ? > k 0 ( mkb 3 ) ( mkb 4 ) . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-call/ob
@ c26 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] ? > k 0 ( mkb 3 ) ( mkb 4 ) . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-call/sk
@ c27 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 ? > k 0 ( mkb 3 ) ( mkb 4 ) . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-nm/go
@ c28 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two28 [B] { : H z ? > k 0 ( mk 3 ) ( mk 4 ) @ B { z } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-nm/ob
@ c29 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { : H z ? > k 0 ( mk 3 ) ( mk 4 ) @ B { z } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// arm-nm/sk
@ c30 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { : H z ? > k 0 ( mk 3 ) ( mk 4 ) @ B { z } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// mt/go
@ c31 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two31 [B] ?? @ ?i { T 1 } { T w → @ B { l } F → @ B { ( mk 4 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// mt/ob
@ c32 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] ?? @ ?i { T 1 } { T w → @ B { l } F → @ B { ( mk 4 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// mt/sk
@ c33 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 ?? @ ?i { T 1 } { T w → @ B { l } F → @ B { ( mk 4 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// nest/go
@ c34 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two34 [B] { : i e 3 { : i f9 4 @ B { l } } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// nest/ob
@ c35 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] { : i e 3 { : i f9 4 @ B { l } } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// nest/sk
@ c36 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 { : i e 3 { : i f9 4 @ B { l } } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit/go
@ c37 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two37 [B] @ B { l } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit/ob
@ c38 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] @ B { l } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// lit/sk
@ c39 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 @ B { l } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litmk/go
@ c40 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two40 [B] @ B { ( mk 3 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litmk/ob
@ c41 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] @ B { ( mk 3 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litmk/sk
@ c42 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 @ B { ( mk 3 ) } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litblk/go
@ c43 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two43 [B] @ B { { : i e 3 ( mk 3 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litblk/ob
@ c44 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] @ B { { : i e 3 ( mk 3 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litblk/sk
@ c45 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 @ B { { : i e 3 ( mk 3 ) } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litblkl/go
@ c46 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two46 [B] @ B { { : i e 3 l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litblkl/ob
@ c47 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] @ B { { : i e 3 l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// litblkl/sk
@ c48 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( sk2 @ B { { : i e 3 l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// asgboom/H
@ c49 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : H y ( id3 l { = l ( mk 9 ) 1 } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `lit-l/go` )
        ( c2 k ) ( settle `lit-l/ob` )
        ( c3 k ) ( settle `lit-l/sk` )
        ( c4 k ) ( settle `lit-mk/go` )
        ( c5 k ) ( settle `lit-mk/ob` )
        ( c6 k ) ( settle `lit-mk/sk` )
        ( c7 k ) ( settle `lit-in/go` )
        ( c8 k ) ( settle `lit-in/ob` )
        ( c9 k ) ( settle `lit-in/sk` )
        ( c10 k ) ( settle `nm/go` )
        ( c11 k ) ( settle `nm/ob` )
        ( c12 k ) ( settle `nm/sk` )
        ( c13 k ) ( settle `call/go` )
        ( c14 k ) ( settle `call/ob` )
        ( c15 k ) ( settle `call/sk` )
        ( c16 k ) ( settle `bare/go` )
        ( c17 k ) ( settle `bare/ob` )
        ( c18 k ) ( settle `bare/sk` )
        ( c19 k ) ( settle `arm-l/go` )
        ( c20 k ) ( settle `arm-l/ob` )
        ( c21 k ) ( settle `arm-l/sk` )
        ( c22 k ) ( settle `arm-mk/go` )
        ( c23 k ) ( settle `arm-mk/ob` )
        ( c24 k ) ( settle `arm-mk/sk` )
        ( c25 k ) ( settle `arm-call/go` )
        ( c26 k ) ( settle `arm-call/ob` )
        ( c27 k ) ( settle `arm-call/sk` )
        ( c28 k ) ( settle `arm-nm/go` )
        ( c29 k ) ( settle `arm-nm/ob` )
        ( c30 k ) ( settle `arm-nm/sk` )
        ( c31 k ) ( settle `mt/go` )
        ( c32 k ) ( settle `mt/ob` )
        ( c33 k ) ( settle `mt/sk` )
        ( c34 k ) ( settle `nest/go` )
        ( c35 k ) ( settle `nest/ob` )
        ( c36 k ) ( settle `nest/sk` )
        ( c37 k ) ( settle `lit/go` )
        ( c38 k ) ( settle `lit/ob` )
        ( c39 k ) ( settle `lit/sk` )
        ( c40 k ) ( settle `litmk/go` )
        ( c41 k ) ( settle `litmk/ob` )
        ( c42 k ) ( settle `litmk/sk` )
        ( c43 k ) ( settle `litblk/go` )
        ( c44 k ) ( settle `litblk/ob` )
        ( c45 k ) ( settle `litblk/sk` )
        ( c46 k ) ( settle `litblkl/go` )
        ( c47 k ) ( settle `litblkl/ob` )
        ( c48 k ) ( settle `litblkl/sk` )
        ( c49 k ) ( settle `asgboom/H` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
