// literal_around_a_named_value_beside_an_argument_that_changes_it_runs_clean: a literal that names a value, given to a call whose later argument assigns the value, gives it away, leaves the function, or panics
// The literal and the name both had the value, or neither
// map: §7.2 | B | runs-clean | - | AGORA-2274: an argument is the caller's until the call is made, and what it names is a name's until then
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
: Q { B b H h }

@ boom i k → H { ? > k 1 { ( panic `x` ) } {} ^ ( mk 9 ) }

: ~ i g_kk 0

@ two1 [A] A x i z → A { ^ x }

@ obs [A] A x i z → i { ^ z }

: PQ { String a i n }

@ vd [A] A x → v {}

@ two2 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two2 [A] A x i z → A { ^ x }

@ two3 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two3 [A] A x i z → A { ^ x }

@ two4 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two4 [A] A x i z → A { ^ x }

@ two5 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two5 [A] A x i z → A { ^ x }

@ two6 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two6 [A] A x i z → A { ^ x }

@ two7 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two7 [A] A x i z → A { ^ x }

@ two10 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two10 [A] A x i z → A { ^ x }

@ two11 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two11 [A] A x i z → A { ^ x }

@ two12 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two12 [A] A x i z → A { ^ x }

@ two13 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two13 [A] A x i z → A { ^ x }

@ two14 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two14 [A] A x i z → A { ^ x }

@ two15 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two15 [A] A x i z → A { ^ x }

@ two16 → P { ^ @ P { ( mk 5 ) ( mk 6 ) } }

@ two16 [A] A x i z → A { ^ x }
// nest
@ c1 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two1 [B] ( two1 [B] @ B { l } 1 ) 2 ) } : !v PanicInfo r ( recover f ) } }
// nestl
@ c2 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : Q y ( two2 [Q] @ Q { ( two2 [B] @ B { l } 1 ) ( mk 3 ) } 2 ) } : !v PanicInfo r ( recover f ) } }
// exit
@ c3 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two3 [B] @ B { l } ? > k 1 { ^ } 3 ) } : !v PanicInfo r ( recover f ) } }
// loop
@ c4 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ~ i z 0 ~ < z 3 { : H q ( mk z ) : B y ( two4 [B] @ B { q } z ) = z + z 1 } } : !v PanicInfo r ( recover f ) } }
// arm
@ c5 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ? > k 1 ( two5 [B] @ B { l } 1 ) @ B { ( mk 5 ) } } : !v PanicInfo r ( recover f ) } }
// argarm
@ c6 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ~ H m ( mk 2 ) : B y ( two6 [B] ? > k 1 @ B { l } @ B { m } 1 ) } : !v PanicInfo r ( recover f ) } }
// read
@ c7 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two7 [B] @ B { l } . l n ) } : !v PanicInfo r ( recover f ) } }
// obs
@ c8 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : i y ( obs [B] @ B { l } 1 ) : i w . l n } : !v PanicInfo r ( recover f ) } }
// void
@ c9 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) ( vd [B] @ B { l } ) : i w . l n } : !v PanicInfo r ( recover f ) } }
// stmt
@ c10 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) ( two10 [B] @ B { l } 1 ) } : !v PanicInfo r ( recover f ) } }
// asg
@ c11 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ~ B y @ B { ( mk 4 ) } = y ( two11 [B] @ B { l } 1 ) } : !v PanicInfo r ( recover f ) } }
// name2
@ c12 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : H b l : B y ( two12 [B] @ B { b } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// opt2
@ c13 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ?B y ( two13 [? B] @ ?B { T @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// strboom
@ c14 i k → v { { : ( @ v ) f \ → v { : ~ String l ( string_from `a long long long long text` ) : PQ y ( two14 [PQ] @ PQ { l 2 } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// blk
@ c15 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : B y ( two15 [B] { : i e 3 @ B { l } } . ( boom k ) n ) } : !v PanicInfo r ( recover f ) } }
// inloop
@ c16 i k → v { { : ( @ v ) f \ → v { = g_kk k : ~ H l ( mk 1 ) : ~ B y @ B { ( mk 4 ) } : ~ i z 0 ~ < z 2 { : H q ( mk z ) = y ( two16 [B] @ B { q } . ( boom z ) n ) = z + z 1 } } : !v PanicInfo r ( recover f ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ( c1 k ) ( settle `nest` )
        ( c2 k ) ( settle `nestl` )
        ( c3 k ) ( settle `exit` )
        ( c4 k ) ( settle `loop` )
        ( c5 k ) ( settle `arm` )
        ( c6 k ) ( settle `argarm` )
        ( c7 k ) ( settle `read` )
        ( c8 k ) ( settle `obs` )
        ( c9 k ) ( settle `void` )
        ( c10 k ) ( settle `stmt` )
        ( c11 k ) ( settle `asg` )
        ( c12 k ) ( settle `name2` )
        ( c13 k ) ( settle `opt2` )
        ( c14 k ) ( settle `strboom` )
        ( c15 k ) ( settle `blk` )
        ( c16 k ) ( settle `inloop` )
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
