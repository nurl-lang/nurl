// result_of_a_call_that_took_a_named_value_into_one_of_its_structs_runs_clean: a function puts its argument into one struct of its result and a value of its own into another; the result is an argument, a statement, or read out of
// The result was taken for a part of the argument: neither value in it was released
// map: §7.6 | A2 | runs-clean | - | AGORA-2268: a result that took the argument over owns it, and all it has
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

: B { H f }
: P { B p B q }
: Q { H p H q }

@ f H a → P { ^ @ P { @ B { a } @ B { ( mk 2 ) } } }

@ g H a → Q { ^ @ Q { a ( mk 2 ) } }

@ f2 H a H b → P { ^ @ P { @ B { a } @ B { b } } }

@ fm H a → P { : H z ( mk 2 ) ^ @ P { @ B { a } @ B { z } } }

@ fs sink H a → P { ^ @ P { @ B { a } @ B { ( mk 2 ) } } }

@ fa H a i c → P { ^ ? > c 1 @ P { @ B { a } @ B { ( mk 2 ) } } @ P { @ B { ( mk 3 ) } @ B { ( mk 4 ) } } }

@ fw H a → P { ^ ( f a ) }

@ see P x → i { ^ + . . . x p f n . . . x q f n }

@ sq Q x → i { ^ + . . x p n . . x q n }

@ eat sink Q x → i { ^ + . . x p n . . x q n }
// ( f l ) arg
@ c1 i k → v { { : H l ( mk 1 ) ( keep ( see ( f l ) ) ) } }
// ( f l ) bind
@ c2 i k → v { { : H l ( mk 1 ) : P y ( f l ) ( keep . . . y q f n ) } }
// ( f l ) id
@ c3 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( f l ) ) ) ) } }
// ( f l ) fld
@ c4 i k → v { { : H l ( mk 1 ) ( keep . . . ( f l ) q f n ) } }
// ( f l ) stmt
@ c5 i k → v { { : H l ( mk 1 ) ( f l ) } }
// ( fm l ) arg
@ c6 i k → v { { : H l ( mk 1 ) ( keep ( see ( fm l ) ) ) } }
// ( fm l ) bind
@ c7 i k → v { { : H l ( mk 1 ) : P y ( fm l ) ( keep . . . y q f n ) } }
// ( fm l ) id
@ c8 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( fm l ) ) ) ) } }
// ( fm l ) fld
@ c9 i k → v { { : H l ( mk 1 ) ( keep . . . ( fm l ) q f n ) } }
// ( fm l ) stmt
@ c10 i k → v { { : H l ( mk 1 ) ( fm l ) } }
// ( fs l ) arg
@ c11 i k → v { { : H l ( mk 1 ) ( keep ( see ( fs l ) ) ) } }
// ( fs l ) bind
@ c12 i k → v { { : H l ( mk 1 ) : P y ( fs l ) ( keep . . . y q f n ) } }
// ( fs l ) id
@ c13 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( fs l ) ) ) ) } }
// ( fs l ) fld
@ c14 i k → v { { : H l ( mk 1 ) ( keep . . . ( fs l ) q f n ) } }
// ( fs l ) stmt
@ c15 i k → v { { : H l ( mk 1 ) ( fs l ) } }
// ( fa l 2 ) arg
@ c16 i k → v { { : H l ( mk 1 ) ( keep ( see ( fa l 2 ) ) ) } }
// ( fa l 2 ) bind
@ c17 i k → v { { : H l ( mk 1 ) : P y ( fa l 2 ) ( keep . . . y q f n ) } }
// ( fa l 2 ) id
@ c18 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( fa l 2 ) ) ) ) } }
// ( fa l 2 ) fld
@ c19 i k → v { { : H l ( mk 1 ) ( keep . . . ( fa l 2 ) q f n ) } }
// ( fa l 2 ) stmt
@ c20 i k → v { { : H l ( mk 1 ) ( fa l 2 ) } }
// ( fa l 1 ) arg
@ c21 i k → v { { : H l ( mk 1 ) ( keep ( see ( fa l 1 ) ) ) } }
// ( fa l 1 ) bind
@ c22 i k → v { { : H l ( mk 1 ) : P y ( fa l 1 ) ( keep . . . y q f n ) } }
// ( fa l 1 ) id
@ c23 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( fa l 1 ) ) ) ) } }
// ( fa l 1 ) fld
@ c24 i k → v { { : H l ( mk 1 ) ( keep . . . ( fa l 1 ) q f n ) } }
// ( fa l 1 ) stmt
@ c25 i k → v { { : H l ( mk 1 ) ( fa l 1 ) } }
// ( fw l ) arg
@ c26 i k → v { { : H l ( mk 1 ) ( keep ( see ( fw l ) ) ) } }
// ( fw l ) bind
@ c27 i k → v { { : H l ( mk 1 ) : P y ( fw l ) ( keep . . . y q f n ) } }
// ( fw l ) id
@ c28 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( fw l ) ) ) ) } }
// ( fw l ) fld
@ c29 i k → v { { : H l ( mk 1 ) ( keep . . . ( fw l ) q f n ) } }
// ( fw l ) stmt
@ c30 i k → v { { : H l ( mk 1 ) ( fw l ) } }
// ( f2 l ( mk 2 ) ) arg
@ c31 i k → v { { : H l ( mk 1 ) ( keep ( see ( f2 l ( mk 2 ) ) ) ) } }
// ( f2 l ( mk 2 ) ) bind
@ c32 i k → v { { : H l ( mk 1 ) : P y ( f2 l ( mk 2 ) ) ( keep . . . y q f n ) } }
// ( f2 l ( mk 2 ) ) id
@ c33 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( f2 l ( mk 2 ) ) ) ) ) } }
// ( f2 l ( mk 2 ) ) fld
@ c34 i k → v { { : H l ( mk 1 ) ( keep . . . ( f2 l ( mk 2 ) ) q f n ) } }
// ( f2 l ( mk 2 ) ) stmt
@ c35 i k → v { { : H l ( mk 1 ) ( f2 l ( mk 2 ) ) } }
// ( f ( mk 1 ) ) arg
@ c36 i k → v { { : H l ( mk 1 ) ( keep ( see ( f ( mk 1 ) ) ) ) } }
// ( f ( mk 1 ) ) bind
@ c37 i k → v { { : H l ( mk 1 ) : P y ( f ( mk 1 ) ) ( keep . . . y q f n ) } }
// ( f ( mk 1 ) ) id
@ c38 i k → v { { : H l ( mk 1 ) ( keep ( see ( id [P] ( f ( mk 1 ) ) ) ) ) } }
// ( f ( mk 1 ) ) fld
@ c39 i k → v { { : H l ( mk 1 ) ( keep . . . ( f ( mk 1 ) ) q f n ) } }
// ( f ( mk 1 ) ) stmt
@ c40 i k → v { { : H l ( mk 1 ) ( f ( mk 1 ) ) } }
// ( g l ) arg
@ c41 i k → v { { : H l ( mk 1 ) ( keep ( sq ( g l ) ) ) } }
// ( g l ) eat
@ c42 i k → v { { : H l ( mk 1 ) ( keep ( eat ( g l ) ) ) } }
// ( g l ) fld
@ c43 i k → v { { : H l ( mk 1 ) ( keep . . ( g l ) q n ) } }

@ main → i {
    : ~ i k 0
    ~ < k 4 {
        ? < k 2 { ( c1 k ) ( settle `( f l ) arg` ) } {}
        ? < k 2 { ( c2 k ) ( settle `( f l ) bind` ) } {}
        ? < k 2 { ( c3 k ) ( settle `( f l ) id` ) } {}
        ? < k 2 { ( c4 k ) ( settle `( f l ) fld` ) } {}
        ? < k 2 { ( c5 k ) ( settle `( f l ) stmt` ) } {}
        ? < k 2 { ( c6 k ) ( settle `( fm l ) arg` ) } {}
        ? < k 2 { ( c7 k ) ( settle `( fm l ) bind` ) } {}
        ? < k 2 { ( c8 k ) ( settle `( fm l ) id` ) } {}
        ? < k 2 { ( c9 k ) ( settle `( fm l ) fld` ) } {}
        ? < k 2 { ( c10 k ) ( settle `( fm l ) stmt` ) } {}
        ? < k 2 { ( c11 k ) ( settle `( fs l ) arg` ) } {}
        ? < k 2 { ( c12 k ) ( settle `( fs l ) bind` ) } {}
        ? < k 2 { ( c13 k ) ( settle `( fs l ) id` ) } {}
        ? < k 2 { ( c14 k ) ( settle `( fs l ) fld` ) } {}
        ? < k 2 { ( c15 k ) ( settle `( fs l ) stmt` ) } {}
        ? < k 2 { ( c16 k ) ( settle `( fa l 2 ) arg` ) } {}
        ? < k 2 { ( c17 k ) ( settle `( fa l 2 ) bind` ) } {}
        ? < k 2 { ( c18 k ) ( settle `( fa l 2 ) id` ) } {}
        ? < k 2 { ( c19 k ) ( settle `( fa l 2 ) fld` ) } {}
        ? < k 2 { ( c20 k ) ( settle `( fa l 2 ) stmt` ) } {}
        ? < k 2 { ( c21 k ) ( settle `( fa l 1 ) arg` ) } {}
        ? < k 2 { ( c22 k ) ( settle `( fa l 1 ) bind` ) } {}
        ? < k 2 { ( c23 k ) ( settle `( fa l 1 ) id` ) } {}
        ? < k 2 { ( c24 k ) ( settle `( fa l 1 ) fld` ) } {}
        ? < k 2 { ( c25 k ) ( settle `( fa l 1 ) stmt` ) } {}
        ? < k 2 { ( c26 k ) ( settle `( fw l ) arg` ) } {}
        ? < k 2 { ( c27 k ) ( settle `( fw l ) bind` ) } {}
        ? < k 2 { ( c28 k ) ( settle `( fw l ) id` ) } {}
        ? < k 2 { ( c29 k ) ( settle `( fw l ) fld` ) } {}
        ? < k 2 { ( c30 k ) ( settle `( fw l ) stmt` ) } {}
        ? < k 2 { ( c31 k ) ( settle `( f2 l ( mk 2 ) ) arg` ) } {}
        ? < k 2 { ( c32 k ) ( settle `( f2 l ( mk 2 ) ) bind` ) } {}
        ? < k 2 { ( c33 k ) ( settle `( f2 l ( mk 2 ) ) id` ) } {}
        ? < k 2 { ( c34 k ) ( settle `( f2 l ( mk 2 ) ) fld` ) } {}
        ? < k 2 { ( c35 k ) ( settle `( f2 l ( mk 2 ) ) stmt` ) } {}
        ? < k 2 { ( c36 k ) ( settle `( f ( mk 1 ) ) arg` ) } {}
        ? < k 2 { ( c37 k ) ( settle `( f ( mk 1 ) ) bind` ) } {}
        ? < k 2 { ( c38 k ) ( settle `( f ( mk 1 ) ) id` ) } {}
        ? < k 2 { ( c39 k ) ( settle `( f ( mk 1 ) ) fld` ) } {}
        ? < k 2 { ( c40 k ) ( settle `( f ( mk 1 ) ) stmt` ) } {}
        ? < k 2 { ( c41 k ) ( settle `( g l ) arg` ) } {}
        ? < k 2 { ( c42 k ) ( settle `( g l ) eat` ) } {}
        ? < k 2 { ( c43 k ) ( settle `( g l ) fld` ) } {}
        = k + k 1
    }
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
