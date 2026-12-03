// interp.nu — an interpreter of nurlc's value-carrying core IR
// (`nurlc --emit-core=values`, AGORA-1021; docs/dev/CORE_IR.md §9).
//
// Untrusted: a test device. It runs a program's IR from `main` and gives
// what the program prints with the runtime's number printers and the
// status it ends with, so a harness can compare them with the compiled
// binary's (tools/ncore/interp.sh). Every mismatch is a gap of the IR or a
// compiler bug. What it does not cover it says, with the reason, and never
// guesses: a computation the IR does not name, an operand the IR does not
// track (`c`), a call of a function it has no model of, a construct it
// does not run.
//
// Numbers are kept as `i`, the 64 bits of the value, normalised to the
// width and sign of their type (`i64`, `i32`, `u8`, `i1`, …) on every
// store. An operator is the one docs/spec.md §6.1 defines (formal/F/Ops.lean
// is the same table in Lean): `+ - *` wrap; `/ %` by zero, and signed
// `MIN / -1`, panic; a shift count outside the width panics.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `coreir.nu`

// What a run of statements ended with.
: i IX_NEXT 0
: i IX_BREAK 1
: i IX_CONTINUE 2
: i IX_RET 3
: i IX_PANIC 4
: i IX_UNSUP 5

// The interpreter's state: what was printed, the value a `ret` gave, and
// the panic's message or the reason a construct is not run.
: IState {
    String out
    String why
    i rv
    i depth
    i steps
    i end
    // the texts the run made: a value of type `i8*` is an index here
    ( Vec String ) strs
    // the last call's `inout` parameters: their positions and final values
    ( Vec i ) outi
    ( Vec i ) outv
}

// The IR's blocks of one function: for each statement that opens one, the
// statement of its `end`, and of its `else` / `loopcond` (-1: none).
: IBlocks {
    ( Vec i ) endof
    ( Vec i ) midof
}

@ _ix_w CoreFn fn i k i j → s { ^ ( core_word fn k j ) }

@ _ix_is CoreFn fn i k i j s want → b { ^ != 0 ( nurl_str_eq ( core_word fn k j ) want ) }

@ _ix_nst CoreFn fn → i { ^ - ( vec_len [i] . fn wstart ) 1 }

@ _ix_blocks CoreFn fn → IBlocks {
    : i n ( _ix_nst fn )
    : ( Vec i ) endof ( vec_new [i] )
    : ( Vec i ) midof ( vec_new [i] )
    : ~ i k 0
    ~ < k n { ( vec_push [i] endof -1 ) ( vec_push [i] midof -1 ) = k + k 1 }
    : ( Vec i ) st ( vec_new [i] )
    = k 0
    ~ < k n {
        : s w ( _ix_w fn k 0 )
        ? | | | | | != 0 ( nurl_str_eq w `scope` ) != 0 ( nurl_str_eq w `if` ) != 0 ( nurl_str_eq w `loop` )
        != 0 ( nurl_str_eq w `match` ) != 0 ( nurl_str_eq w `foreach` ) != 0 ( nurl_str_eq w `defer` ) {
            ( vec_push [i] st k )
        } {
            ? | != 0 ( nurl_str_eq w `else` ) != 0 ( nurl_str_eq w `loopcond` ) {
                : i m ( vec_len [i] st )
                ? > m 0 { ( vec_put [i] midof ( vec_at [i] st - m 1 ) k ) } {}
            } {
                ? != 0 ( nurl_str_eq w `end` ) {
                    : i o ?? ( vec_pop [i] st ) { T x → x F _ → -1 }
                    ? >= o 0 { ( vec_put [i] endof o k ) } {}
                } {}
            }
        }
        = k + k 1
    }
    ^ @ IBlocks { endof midof }
}

// A decimal number, or `none`.
@ _ix_num s w i a → ?i {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    : ~ i k a
    : ~ b neg F
    ? & < k n == ( slice_byte t k ) 45 { = neg T = k + k 1 } {}
    ? >= k n { ^ @ ?i { F } } {}
    : ~ i v 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | < c 48 > c 57 { ^ @ ?i { F } } {}
        = v - * v 10 - c 48
        = k + k 1
    }
    ^ @ ?i { T ? neg v - 0 v }
}

// A type's width in bits and whether it is signed; width 0: not an
// integer type the interpreter runs.
@ _ix_width s ty → i {
    ? != 0 ( nurl_str_eq ty `i64` ) { ^ 64 } {}
    ? != 0 ( nurl_str_eq ty `u64` ) { ^ 64 } {}
    ? != 0 ( nurl_str_eq ty `i32` ) { ^ 32 } {}
    ? != 0 ( nurl_str_eq ty `u32` ) { ^ 32 } {}
    ? != 0 ( nurl_str_eq ty `i16` ) { ^ 16 } {}
    ? != 0 ( nurl_str_eq ty `u16` ) { ^ 16 } {}
    ? != 0 ( nurl_str_eq ty `i8` ) { ^ 8 } {}
    ? != 0 ( nurl_str_eq ty `u8` ) { ^ 8 } {}
    ? != 0 ( nurl_str_eq ty `i1` ) { ^ 1 } {}
    ^ 0
}

// (`i1` is a `b`: one bit, no sign)
@ _ix_signed s ty → b { ^ & == ( nurl_str_get ty 0 ) 105 == 0 ( nurl_str_eq ty `i1` ) }

// 2^w - 1 for 0 < w < 64.
@ _ix_mask i w → i { ^ - << 1 w 1 }

// `x` as a value of a type of width `w`, signed or not.
@ _ix_norm i x i w b sg → i {
    ? | >= w 64 <= w 0 { ^ x } {}
    : i m & x ( _ix_mask w )
    ? & sg != 0 & m << 1 - w 1 { ^ - m << 1 w } {}
    ^ m
}

// Unsigned 64-bit comparison and division.
@ _ix_ult i a i b → b { ^ < ^^ a -9223372036854775808 ^^ b -9223372036854775808 }

@ _ix_lshr i a i n → i {
    ? == n 0 { ^ a } {}
    ^ & >> a n ( _ix_mask - 64 n )
}

@ _ix_udiv i a i b → i {
    ? < b 0 { ^ ? ( _ix_ult a b ) 0 1 } {}
    ? >= a 0 { ^ / a b } {}
    : i q << / ( _ix_lshr a 1 ) b 1
    : i r - a * q b
    ^ ? ( _ix_ult r b ) q + q 1
}

// The bytes `x<hex>` spells.
@ _ix_hexd i c → i {
    ? & >= c 48 <= c 57 { ^ - c 48 } {}
    ? & >= c 97 <= c 102 { ^ - c 87 } {}
    ^ -1
}

@ _ix_unhex s w → ?String {
    : ( Slice u ) t ( slice_of_str w )
    : i n ( slice_len [u] t )
    ? | < n 1 != ( slice_byte t 0 ) 120 { ^ @ ?String { F } } {}
    ? != 1 % n 2 { ^ @ ?String { F } } {}
    : ~ String out ( string_new )
    : ~ i k 1
    ~ < k n {
        : i hi ( _ix_hexd ( slice_byte t k ) )
        : i lo ( _ix_hexd ( slice_byte t + k 1 ) )
        ? | < hi 0 < lo 0 { ^ @ ?String { F } } {}
        ( string_push_char out + * hi 16 lo )
        = k + k 2
    }
    ^ @ ?String { T out }
}

// The value a `c` operand `oi` of statement `k` carries (`@<oi>=<value>`
// among the line's values), if it carries one: a text `x<hex>` is made a
// text of the run.
@ _ix_cval CoreFn fn inout IState st i k i oi → ?i {
    : String key ( string_from `@` )
    ( string_push_int key oi )
    ( string_push_str key `=` )
    : i kl ( string_len key )
    : ~ i q 0
    ~ < q ( core_nvwords fn k ) {
        : String rest ( string_from ( core_vword fn k q ) )
        ? & > ( string_len rest ) kl ( string_starts_with rest ( string_data key ) ) {
            : String tx ( string_substr rest kl - ( string_len rest ) kl )
            : String txt ?? ( _ix_unhex ( string_data tx ) ) { T x → x F → { ^ @ ?i { F } } }
            : i id ( vec_len [String] . st strs )
            ( vec_push [String] . st strs txt )
            ^ @ ?i { T id }
        } {}
        = q + q 1
    }
    ^ @ ?i { F }
}

// The value of operand `w`, the `oi`-th of statement `k`, in the frame, or
// the reason it has none.
@ _ix_op CoreFn fn ( Vec i ) vals inout IState st i k i oi s w → !i String {
    ? != 0 ( nurl_str_eq w `T` ) { ^ @ !i String { T 1 } } {}
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 {
        : i id ?? ( _ix_num w 1 ) { T x → x F _ → -1 }
        : i p ( core_var_pos fn id )
        // (a frame holds two words a variable: its value, and whether the
        // run gave it one - a variable the IR reads before any statement
        // gave it a value is not run, never read as 0)
        ? >= p 0 {
            ? == 0 ( vec_at [i] vals + * p 2 1 ) {
                : String m ( string_from `a variable read before the IR gives it a value: ` )
                ( string_push_str m w )
                ^ @ !i String { F m }
            } {}
            ^ @ !i String { T ( vec_at [i] vals * p 2 ) }
        } {}
    } {}
    ? != 0 ( nurl_str_eq w `c` ) {
        ?? ( _ix_cval fn st k oi ) { T x → { ^ @ !i String { T x } } F → {} }
        ^ @ !i String { F ( string_from `an operand the IR does not track (c)` ) }
    } {}
    : String m ( string_from `an operand that is no number of the frame: ` )
    ( string_push_str m w )
    ^ @ !i String { F m }
}

// The type of variable `id`.
@ _ix_vty CoreFn fn i id → s {
    : i r ( core_var fn id )
    ? < r 0 { ^ `` } {}
    ^ ( string_data . ( vec_at [CoreVar] . fn vars r ) ty )
}

@ _ix_opty CoreFn fn s w → s {
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 {
        : i id ?? ( _ix_num w 1 ) { T x → x F _ → -1 }
        ^ ( _ix_vty fn id )
    } {}
    ^ `i1`
}

@ _ix_unsup inout IState st s why → i {
    = . st why ( string_from why )
    ^ IX_UNSUP
}

@ _ix_unsup2 inout IState st s a s b → i {
    : String m ( string_from a )
    ( string_push_str m b )
    = . st why m
    ^ IX_UNSUP
}

@ _ix_panic inout IState st s why → i {
    = . st why ( string_from why )
    ^ IX_PANIC
}

// A computation: operator `op` of the IR (`:: <op> <type>`) on the
// operands of statement `k` from word `w0` (`n` of them); the result in
// st.rv, of type `rty`.
@ _ix_compute CoreFn fn ( Vec i ) vals inout IState st i k i w0 i ob i n s op s rty → i {
    ? | | < n 1 > n 2 & == n 1 & & == 0 ( nurl_str_eq op `not` ) == 0 ( nurl_str_eq op `conv` ) == 0 ( nurl_str_eq op `bnot` ) {
        ^ ( _ix_unsup2 st `a computation of this many operands: ` op )
    } {}
    : s w1 ( _ix_w fn k w0 )
    : i a ?? ( _ix_op fn vals st k ob w1 ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
    : s oty ( _ix_opty fn w1 )
    : i ow ( _ix_width oty )
    : i rw ( _ix_width rty )
    ? | == ow 0 == rw 0 { ^ ( _ix_unsup2 st `a computation on a type the interpreter does not run: ` oty ) } {}
    : b sg ( _ix_signed oty )
    ? == n 1 {
        // `!` is over a `b` only (gen_unary_not); `~` is xor -1
        ? != 0 ( nurl_str_eq op `not` ) {
            ? != ow 1 { ^ ( _ix_unsup st `a logical not of a number that is no b` ) } {}
            = . st rv ( _ix_norm ^^ a 1 rw ( _ix_signed rty ) )
            ^ IX_NEXT
        } {}
        ? != 0 ( nurl_str_eq op `bnot` ) {
            = . st rv ( _ix_norm ^^ a -1 rw ( _ix_signed rty ) )
            ^ IX_NEXT
        } {}
        // conv: the source's sign extends a widening; a narrowing truncates
        = . st rv ( _ix_norm a rw ( _ix_signed rty ) )
        ^ IX_NEXT
    } {}
    : i b ?? ( _ix_op fn vals st k + ob 1 ( _ix_w fn k + w0 1 ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
    : ~ i r 0
    : ~ b cmp F
    ? != 0 ( nurl_str_eq op `add` ) { = r + a b } {
        ? != 0 ( nurl_str_eq op `sub` ) { = r - a b } {
            ? != 0 ( nurl_str_eq op `mul` ) { = r * a b } {
                ? != 0 ( nurl_str_eq op `and` ) { = r & a b } {
                    ? != 0 ( nurl_str_eq op `or` ) { = r | a b } {
                        ? != 0 ( nurl_str_eq op `xor` ) { = r ^^ a b } {
                            ? | != 0 ( nurl_str_eq op `div` ) != 0 ( nurl_str_eq op `rem` ) {
                                : b dv != 0 ( nurl_str_eq op `div` )
                                ? == b 0 { ^ ( _ix_panic st ? dv `division by zero` `remainder by zero` ) } {}
                                ? sg {
                                    : i mn ? >= ow 64 -9223372036854775808 - 0 << 1 - ow 1
                                    ? & == a mn == b -1 { ^ ( _ix_panic st ? dv `division overflow` `remainder overflow` ) } {}
                                    = r ? dv / a b % a b
                                } {
                                    : i q ( _ix_udiv a b )
                                    = r ? dv q - a * q b
                                }
                            } {
                                ? | != 0 ( nurl_str_eq op `shl` ) != 0 ( nurl_str_eq op `shr` ) {
                                    ? | < b 0 >= b ow { ^ ( _ix_panic st `shift amount out of range` ) } {}
                                    ? != 0 ( nurl_str_eq op `shl` ) { = r << a b } {
                                        ? sg { = r >> a b } { = r ( _ix_lshr a b ) }
                                    }
                                } {
                                    = cmp T
                                    : b lt ? sg < a b ( _ix_ult a b )
                                    : b gt ? sg > a b ( _ix_ult b a )
                                    ? != 0 ( nurl_str_eq op `eq` ) { = r ? == a b 1 0 } {
                                        ? != 0 ( nurl_str_eq op `ne` ) { = r ? != a b 1 0 } {
                                            ? != 0 ( nurl_str_eq op `lt` ) { = r ? lt 1 0 } {
                                                ? != 0 ( nurl_str_eq op `le` ) { = r ? gt 0 1 } {
                                                    ? != 0 ( nurl_str_eq op `gt` ) { = r ? gt 1 0 } {
                                                        ? != 0 ( nurl_str_eq op `ge` ) { = r ? lt 0 1 } {
                                                            ^ ( _ix_unsup2 st `an operator the interpreter does not run: ` op )
                                                        } } } } } }
                                } } } } } } } }
    = . st rv ( _ix_norm r rw ( _ix_signed rty ) )
    ^ IX_NEXT
}

// The right-hand side of statement `k` from word `j`: its value in st.rv.
@ _ix_rv CoreIR ir CoreFn fn inout ( Vec i ) vals inout IState st i k i j i ob → i {
    : s kind ( _ix_w fn k j )
    ? != 0 ( nurl_str_eq kind `none` ) { = . st rv 0 ^ IX_NEXT } {}
    ? != 0 ( nurl_str_eq kind `use` ) {
        : i v ?? ( _ix_op fn vals st k ob ( _ix_w fn k + j 1 ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
        = . st rv v
        ^ IX_NEXT
    } {}
    ? != 0 ( nurl_str_eq kind `scalar` ) {
        : i n ?? ( _ix_num ( _ix_w fn k + j 1 ) 0 ) { T x → x F _ → -1 }
        ? == 0 ( core_nvwords fn k ) { ^ ( _ix_unsup st `a computation the IR does not name (no values)` ) } {}
        : s op ( core_vword fn k 0 )
        ? & != 0 ( nurl_str_eq op `const` ) != 0 ( nurl_str_eq ( core_vword fn k 1 ) `i8*` ) {
            : String txt ?? ( _ix_unhex ( core_vword fn k 2 ) ) { T x → x F → { ^ ( _ix_unsup st `a text constant that is not x<hex>` ) } }
            = . st rv ( vec_len [String] . st strs )
            ( vec_push [String] . st strs txt )
            ^ IX_NEXT
        } {}
        ? != 0 ( nurl_str_eq op `const` ) {
            : i v ?? ( _ix_num ( core_vword fn k 2 ) 0 ) { T x → x F _ → { ^ ( _ix_unsup st `a constant that is no integer` ) } }
            : s cty ( core_vword fn k 1 )
            ? == 0 ( _ix_width cty ) { ^ ( _ix_unsup2 st `a constant of a type the interpreter does not run: ` cty ) } {}
            = . st rv ( _ix_norm v ( _ix_width cty ) ( _ix_signed cty ) )
            ^ IX_NEXT
        } {}
        ^ ( _ix_compute fn vals st k + j 2 ob n op ( core_vword fn k 1 ) )
    } {}
    ? != 0 ( nurl_str_eq kind `call` ) {
        : s callee ( _ix_w fn k + j 1 )
        : i n ?? ( _ix_num ( _ix_w fn k + j 2 ) 0 ) { T x → x F _ → -1 }
        : ( Vec i ) args ( vec_new [i] )
        : ~ i a 0
        ~ < a n {
            : i v ?? ( _ix_op fn vals st k + ob a ( _ix_w fn k + + j 3 a ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
            ( vec_push [i] args v )
            = a + a 1
        }
        : i rc ( _ix_call ir callee args st )
        ? != rc IX_NEXT { ^ rc } {}
        // an `inout` argument gets the parameter's last value back: the
        // borrow rules let nothing else reach it during the call
        : i rv . st rv
        : ~ i q 0
        ~ < q ( vec_len [i] . st outi ) {
            : i pa ( vec_at [i] . st outi q )
            : i p ( _ix_place fn ( _ix_w fn k + + j 3 pa ) )
            ? < p 0 { ^ ( _ix_unsup2 st `an inout argument that is no whole variable: ` callee ) } {}
            ( _ix_store fn vals p ( vec_at [i] . st outv q ) )
            = q + q 1
        }
        = . st rv rv
        ^ IX_NEXT
    } {}
    ^ ( _ix_unsup2 st `a right-hand side the interpreter does not run: ` kind )
}

// The variable a place names (a whole `vN`), or -1.
@ _ix_place CoreFn fn s w → i {
    ? & > ( nurl_str_len w ) 1 == ( nurl_str_get w 0 ) 118 {
        : i id ?? ( _ix_num w 1 ) { T x → x F _ → -1 }
        ^ ( core_var_pos fn id )
    } {}
    ^ -1
}

// Store `v` in variable position `p`, normalised to its type.
@ _ix_store CoreFn fn inout ( Vec i ) vals i p i v → v {
    : s ty ( string_data . ( vec_at [CoreVar] . fn vars ( vec_at [i] . fn vrec p ) ) ty )
    : i w ( _ix_width ty )
    ( vec_put [i] vals * p 2 ? == w 0 v ( _ix_norm v w ( _ix_signed ty ) ) )
    ( vec_put [i] vals + * p 2 1 1 )
}

// Statements [a, z) of `fn`.
@ _ix_range CoreIR ir CoreFn fn IBlocks bl inout ( Vec i ) vals inout IState st i a i z → i {
    : ~ i k a
    ~ < k z {
        = . st steps + . st steps 1
        ? > . st steps 50000000 { ^ ( _ix_unsup st `a run longer than the interpreter's bound` ) } {}
        : s w ( _ix_w fn k 0 )
        ? | | | != 0 ( nurl_str_eq w `line` ) != 0 ( nurl_str_eq w `drop` ) != 0 ( nurl_str_eq w `nop` ) == 0 ( nurl_str_len w ) {
            = k + k 1
        } {
            ? != 0 ( nurl_str_eq w `scope` ) {
                : i e ( vec_at [i] . bl endof k )
                ? < e 0 { ^ ( _ix_unsup st `a scope with no end` ) } {}
                : i r ( _ix_range ir fn bl vals st + k 1 e )
                ? != r IX_NEXT { ^ r } {}
                = k + e 1
            } {
                ? != 0 ( nurl_str_eq w `let` ) {
                    : i id ?? ( _ix_num ( _ix_w fn k 1 ) 0 ) { T x → x F _ → -1 }
                    : i p ( core_var_pos fn id )
                    ? < p 0 { ^ ( _ix_unsup st `a let of no variable` ) } {}
                    // (`let t none` declares a join's temporary: no value yet)
                    ? ! ( _ix_is fn k 2 `none` ) {
                        : i r ( _ix_rv ir fn vals st k 2 0 )
                        ? != r IX_NEXT { ^ r } {}
                        ( _ix_store fn vals p . st rv )
                    } {}
                    = k + k 1
                } {
                    ? != 0 ( nurl_str_eq w `assign` ) {
                        : i p ( _ix_place fn ( _ix_w fn k 1 ) )
                        ? < p 0 { ^ ( _ix_unsup2 st `an assignment to a place the interpreter does not run: ` ( _ix_w fn k 1 ) ) } {}
                        : i r ( _ix_rv ir fn vals st k 2 1 )
                        ? != r IX_NEXT { ^ r } {}
                        ( _ix_store fn vals p . st rv )
                        = k + k 1
                    } {
                        ? != 0 ( nurl_str_eq w `eval` ) {
                            // (a computation whose value is not taken and that the IR does
                            // not name reads its operands in place: an aggregate read where
                            // a call reads it, core_arg_read; it changes nothing)
                            ? & ( _ix_is fn k 1 `scalar` ) == 0 ( core_nvwords fn k ) { = k + k 1 } {
                                : i r ( _ix_rv ir fn vals st k 1 0 )
                                ? != r IX_NEXT { ^ r } {}
                                = k + k 1
                            }
                        } {
                            ? != 0 ( nurl_str_eq w `if` ) {
                                : i c ?? ( _ix_op fn vals st k 0 ( _ix_w fn k 1 ) ) { T x → x F e → { ^ ( _ix_unsup st ( string_data e ) ) } }
                                : i e ( vec_at [i] . bl endof k )
                                : i m ( vec_at [i] . bl midof k )
                                ? < e 0 { ^ ( _ix_unsup st `an if with no end` ) } {}
                                : i ez ? < m 0 e m
                                : i r ? != c 0 ( _ix_range ir fn bl vals st + k 1 ez ) ? < m 0 IX_NEXT ( _ix_range ir fn bl vals st + m 1 e )
                                ? != r IX_NEXT { ^ r } {}
                                = k + e 1
                            } {
                                ? != 0 ( nurl_str_eq w `loop` ) {
                                    : i e ( vec_at [i] . bl endof k )
                                    : i m ( vec_at [i] . bl midof k )
                                    ? | < e 0 < m 0 { ^ ( _ix_unsup st `a loop with no loopcond or end` ) } {}
                                    : ~ b go T
                                    ~ go {
                                        // (each round counts, an empty one too)
                                        = . st steps + . st steps 1
                                        ? > . st steps 50000000 { ^ ( _ix_unsup st `a run longer than the interpreter's bound` ) } {}
                                        : i rc ( _ix_range ir fn bl vals st + k 1 m )
                                        ? != rc IX_NEXT { ^ rc } {}
                                        : i c ?? ( _ix_op fn vals st m 0 ( _ix_w fn m 1 ) ) { T x → x F ex → { ^ ( _ix_unsup st ( string_data ex ) ) } }
                                        ? == c 0 { = go F } {
                                            : i r ( _ix_range ir fn bl vals st + m 1 e )
                                            ? == r IX_BREAK { = go F } {
                                                ? & != r IX_NEXT != r IX_CONTINUE { ^ r } {}
                                            }
                                        }
                                    }
                                    = k + e 1
                                } {
                                    ? != 0 ( nurl_str_eq w `ret` ) {
                                        : s o ( _ix_w fn k 1 )
                                        ? != 0 ( nurl_str_eq o `-` ) { = . st rv 0 ^ IX_RET } {}
                                        : i v ?? ( _ix_op fn vals st k 0 o ) { T x → x F ex → { ^ ( _ix_unsup st ( string_data ex ) ) } }
                                        = . st rv v
                                        ^ IX_RET
                                    } {
                                        ? != 0 ( nurl_str_eq w `break` ) { ^ IX_BREAK } {
                                            ? != 0 ( nurl_str_eq w `continue` ) { ^ IX_CONTINUE } {
                                                ^ ( _ix_unsup2 st `a statement the interpreter does not run: ` w )
                                            } } } } } } } } } }
    }
    ^ IX_NEXT
}

// A call of `callee` on `args`: a function of the IR, or a runtime
// printer of numbers. Its value in st.rv.
@ _ix_call CoreIR ir s callee ( Vec i ) args inout IState st → i {
    : i na ( vec_len [i] args )
    // (this call's `inout` values only: a printer has none, and an earlier
    // call's are no one's now)
    = . st outi ( vec_new [i] )
    = . st outv ( vec_new [i] )
    ? & == na 1 | | != 0 ( nurl_str_eq callee `nurl_print` ) != 0 ( nurl_str_eq callee `nurl_println` ) != 0 ( nurl_str_eq callee `puts` ) {
        : i si ( vec_at [i] args 0 )
        ? | < si 0 >= si ( vec_len [String] . st strs ) { ^ ( _ix_unsup2 st `a text the interpreter did not make, printed by ` callee ) } {}
        ( string_push_str . st out ( string_data ( vec_at [String] . st strs si ) ) )
        ? == 0 ( nurl_str_eq callee `nurl_print` ) { ( string_push_str . st out `\n` ) } {}
        = . st rv 0
        ^ IX_NEXT
    } {}
    ? & == na 1 | != 0 ( nurl_str_eq callee `nurl_print_int` ) != 0 ( nurl_str_eq callee `nurl_println_int` ) {
        ( string_push_int . st out ( vec_at [i] args 0 ) )
        ? != 0 ( nurl_str_eq callee `nurl_println_int` ) { ( string_push_str . st out `\n` ) } {}
        = . st rv 0
        ^ IX_NEXT
    } {}
    : ~ i fi -1
    : ~ i k 0
    ~ & < fi 0 < k ( vec_len [CoreFn] . ir fns ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [CoreFn] . ir fns k ) name ) callee ) { = fi k } {}
        = k + k 1
    }
    ? < fi 0 { ^ ( _ix_unsup2 st `a call of a function the interpreter has no model of: ` callee ) } {}
    : CoreFn fn ( vec_at [CoreFn] . ir fns fi )
    ? != na . fn np { ^ ( _ix_unsup2 st `a call with another number of arguments than parameters: ` callee ) } {}
    ? > . st depth 300 { ^ ( _ix_unsup st `a call deeper than the interpreter's bound` ) } {}
    = . st depth + . st depth 1
    : IBlocks bl ( _ix_blocks fn )
    : ~ ( Vec i ) vals ( vec_new [i] )
    = k 0
    ~ < k ( vec_len [i] . fn vids ) { ( vec_push [i] vals 0 ) ( vec_push [i] vals 0 ) = k + k 1 }
    // parameters: the variables of kind 0, in the order of their `v` lines
    : ~ i pa 0
    = k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? & == . cv kind 0 < pa na {
            ( _ix_store fn vals ( core_var_pos fn . cv id ) ( vec_at [i] args pa ) )
            = pa + pa 1
        } {}
        = k + k 1
    }
    : i r ( _ix_range ir fn bl vals st 0 ( _ix_nst fn ) )
    = . st depth - . st depth 1
    = . st outi ( vec_new [i] )
    = . st outv ( vec_new [i] )
    = pa 0
    = k 0
    ~ < k ( vec_len [CoreVar] . fn vars ) {
        : CoreVar cv ( vec_at [CoreVar] . fn vars k )
        ? == . cv kind 0 {
            ? != 0 & . cv flags 2 {
                ( vec_push [i] . st outi pa )
                ( vec_push [i] . st outv ( vec_at [i] vals * ( core_var_pos fn . cv id ) 2 ) )
            } {}
            = pa + pa 1
        } {}
        = k + k 1
    }
    ? == r IX_RET { ^ IX_NEXT } {}
    ? == r IX_NEXT { = . st rv 0 ^ IX_NEXT } {}
    ? | == r IX_BREAK == r IX_CONTINUE { ^ ( _ix_unsup st `a break or continue outside a loop` ) } {}
    ^ r
}

// Run `main` of the IR: what it printed, how it ended (IX_RET with its
// value in st.rv, IX_PANIC, IX_UNSUP), and the message.
@ interp_main CoreIR ir → IState {
    : ~ IState st @ IState { ( string_new ) ( string_new ) 0 0 0 0 ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) }
    // (a global set at start: its initialiser runs before main, and the
    // interpreter does not run it)
    ? > ( vec_len [CoreInit] . ir inits ) 0 {
        : CoreInit gi ( vec_at [CoreInit] . ir inits 0 )
        = . st end ( _ix_unsup2 st `a global set at start, before main, by ` ( string_data . gi func ) )
        ^ st
    } {}
    : ( Vec i ) none ( vec_new [i] )
    : i r ( _ix_call ir `main` none st )
    = . st end ? == r IX_NEXT IX_RET r
    ^ st
}
