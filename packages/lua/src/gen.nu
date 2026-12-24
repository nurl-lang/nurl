// gen.nu — a parsed function into register bytecode.
//
// A local variable has a register for as long as it is in sight; what an
// expression needs meanwhile is taken from the registers above, as from
// a stack. `free` is the first one not in use.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`
$ `code.nu`
$ `ast.nu`
$ `arith.nu`

: Label { String name i pc i nactive i line }

// A jump to a label not seen yet: its instruction, and the Close before
// it when it may leave the scope of a variable to close.
: Pending { String name i at i close i nactive i line }

: Gen {
    ( Vec Ins ) code
    ( Vec i ) lines
    ( Vec Value ) ks
    // Constant → its place in `ks`; floats by their bits.
    ( Rc Table ) kmap
    ( Rc Table ) kflt
    ( Vec ( Rc Proto ) ) protos
    ( Vec LocVar ) locs
    // The register of each variable, and those in sight.
    ( Vec i ) reg_of
    ( Vec i ) active
    ( Vec Label ) labels
    ( Vec Pending ) gotos
    ( Rc LStr ) source
    ( Rc LStr ) short
    i free
    // The registers below this one belong to variables.
    i vars_end
    i nregs
    // The variables to close in sight.
    i tbcs
    i line
    ? String err
}

: i MAX_REGS 255

// ── Emitting ────────────────────────────────────────────────────────

@ __fail inout Gen g i line s msg → v {
    ?? . g err { T _e → { ^ } F → {} }
    : String o ( string_clone . ( rc_get [LStr] . g short ) text )
    ( string_push_char o 58 )
    ( string_push_int o line )
    ( string_push_str o `: ` )
    ( string_push_str o msg )
    = . g err @ ?String { T o }
}

@ __pc Gen g → i { ^ ( vec_len [Ins] . g code ) }

@ __emit inout Gen g Op op i a i b i c i d → i {
    ( vec_push [Ins] . g code @ Ins { op a b c d } )
    ( vec_push [i] . g lines . g line )
    ^ - ( __pc g ) 1
}

// The jump at `at` goes to `to`.
@ __patch Gen g i at i to → v {
    : Ins x ( vec_at [Ins] . g code at )
    ( vec_put [Ins] . g code at @ Ins { . x op . x a . x b . x c to } )
}

@ __patch_here Gen g ( Vec i ) jumps → v {
    : i to ( __pc g )
    ~ at jumps { ( __patch g at to ) }
}

@ __tmps inout Gen g i n → i {
    : i r . g free
    = . g free + r n
    ? > . g free . g nregs {
        = . g nregs . g free
        ? > . g free MAX_REGS { ( __fail g . g line `function or expression needs too many registers` ) } {}
    } {}
    ^ r
}

@ __tmp inout Gen g → i { ^ ( __tmps g 1 ) }

@ __konst inout Gen g Value v → i {
    : Table m ( rc_get [Table] ?? v { Num _x → . g kflt _ → . g kmap } )
    : Value key ?? v {
        // (The halves change places: a float's low bits are mostly 0.)
        Num x → { : i w ( f64_to_bits x ) @ Value { Int | << w 32 # i >> # u64 w 32 } }
        _ → ( mem_dup v )
    }
    ?? ( tab_get m key ) { Int k → { ^ k } _ → {} }
    ( vec_push [Value] . g ks ( mem_dup v ) )
    : i k - ( vec_len [Value] . g ks ) 1
    ( tab_set m key @ Value { Int k } )
    ^ k
}

@ __kstr inout Gen g ( Rc LStr ) x → i { ^ ( __konst g @ Value { Str ( rc_clone [LStr] x ) } ) }

// ── Variables ───────────────────────────────────────────────────────

@ __is_captured FuncAst f i id → b { ^ != 0 ( vec_at [i] . f captured id ) }

@ __reg Gen g i id → i { ^ ( vec_at [i] . g reg_of id ) }

// The variable comes in sight, its value already in register r.
@ __open inout Gen g FuncAst f i id i r → v {
    ( vec_put [i] . g reg_of id r )
    = . g vars_end + r 1
    ( vec_push [i] . g active id )
    ? ( __is_captured f id ) { : i _x ( __emit g @ Op { MkRef } r 0 0 0 ) } {}
    ( vec_push [LocVar] . g locs @ LocVar { ( string_clone . ( vec_at [VarInfo] . f vars id ) name ) r ( __pc g ) -1 } )
}

// Registers a loop keeps for itself, named for `debug`.
@ __hidden inout Gen g i from i n → i {
    : i at ( vec_len [LocVar] . g locs )
    : ~ i k 0
    ~ < k n {
        ( vec_push [LocVar] . g locs @ LocVar { ( string_from `(for state)` ) + from k ( __pc g ) 0x7FFFFFFF } )
        = k + k 1
    }
    ^ at
}

@ __hidden_end Gen g i at i n → v {
    : ~ i k at
    ~ < k + at n {
        : LocVar x ( vec_at [LocVar] . g locs k )
        ( vec_put [LocVar] . g locs k @ LocVar { ( string_clone . x name ) . x reg . x from ( __pc g ) } )
        = k + k 1
    }
}

// The variables past the first `n` go out of sight, and their registers
// are free again.
@ __shut inout Gen g i n → v {
    : i r ? < n ( vec_len [i] . g active ) ( __reg g ( vec_at [i] . g active n ) ) . g free
    : ~ i left - ( vec_len [i] . g active ) n
    : ~ i k - ( vec_len [LocVar] . g locs ) 1
    ~ & > left 0 >= k 0 {
        : LocVar x ( vec_at [LocVar] . g locs k )
        ? < . x to 0 {
            ( vec_put [LocVar] . g locs k @ LocVar { ( string_clone . x name ) . x reg . x from ( __pc g ) } )
            = left - left 1
        } {}
        = k - k 1
    }
    ( vec_truncate [i] . g active n )
    = . g free r
    = . g vars_end ? > n 0 + 1 ( __reg g ( vec_at [i] . g active - n 1 ) ) 0
}

// ── Labels and jumps ────────────────────────────────────────────────

: Scope { i active i free i labels i gotos i tbcs }

@ __enter Gen g → Scope {
    ^ @ Scope {
        ( vec_len [i] . g active ) . g free ( vec_len [Label] . g labels ) ( vec_len [Pending] . g gotos ) . g tbcs
    }
}

@ __leave inout Gen g Scope sc → v {
    ? > . g tbcs . sc tbcs { : i _x ( __emit g @ Op { Close } . sc free 0 0 0 ) } {}
    = . g tbcs . sc tbcs
    ( __shut g . sc active )
    = . g free . sc free
    ( vec_truncate [Label] . g labels . sc labels )
    : ~ i k . sc gotos
    ~ < k ( vec_len [Pending] . g gotos ) {
        : Pending p ( vec_at [Pending] . g gotos k )
        ? > . p nactive . sc active {
            ( vec_put [Pending] . g gotos k @ Pending { ( string_clone . p name ) . p at . p close . sc active . p line } )
        } {}
        = k + k 1
    }
}

@ __find_label Gen g String name → i {
    : ~ i k - ( vec_len [Label] . g labels ) 1
    ~ >= k 0 {
        ? ( string_eq . ( vec_at [Label] . g labels k ) name name ) { ^ k } {}
        = k - k 1
    }
    ^ -1
}

// The register from which a jump to a place with n variables in sight
// closes.
@ __close_from Gen g i n → i {
    ^ ? < n ( vec_len [i] . g active ) ( __reg g ( vec_at [i] . g active n ) ) . g free
}

@ __goto inout Gen g String name i line → v {
    : i l ( __find_label g name )
    ? >= l 0 {
        : Label x ( vec_at [Label] . g labels l )
        : i pc . x pc
        ? > . g tbcs 0 { : i _x ( __emit g @ Op { Close } ( __close_from g . x nactive ) 0 0 0 ) } {}
        : i _j ( __emit g @ Op { Jmp } 0 0 0 pc )
        ^
    } {}
    : i close ? > . g tbcs 0 ( __emit g @ Op { Close } MAX_REGS 0 0 0 ) -1
    : i at ( __emit g @ Op { Jmp } 0 0 0 0 )
    ( vec_push [Pending] . g gotos @ Pending { ( string_clone name ) at close ( vec_len [i] . g active ) line } )
}

// A label here: the jumps of this block that wait for it get their place.
@ __label inout Gen g FuncAst f String name i line i first_goto b last i block_active → v {
    : i old ( __find_label g name )
    ? >= old 0 {
        : String m ( string_from `label '` )
        ( string_append m name )
        ( string_push_str m `' already defined on line ` )
        ( string_push_int m . ( vec_at [Label] . g labels old ) line )
        ( __fail g line ( string_data m ) )
        ^
    } {}
    // At the end of its block, the block's variables are out of sight.
    : i nactive ? last block_active ( vec_len [i] . g active )
    ( vec_push [Label] . g labels @ Label { ( string_clone name ) ( __pc g ) nactive line } )
    ( __resolve g f name nactive first_goto )
}

@ __resolve inout Gen g FuncAst f String name i nactive i first_goto → v {
    : i pc ( __pc g )
    : ~ i k first_goto
    ~ < k ( vec_len [Pending] . g gotos ) {
        : Pending p ( vec_at [Pending] . g gotos k )
        ? ( string_eq . p name name ) {
            ? < . p nactive nactive {
                : i id ( vec_at [i] . g active . p nactive )
                : String m ( string_from `<goto ` )
                ( string_append m name )
                ( string_push_str m `> at line ` )
                ( string_push_int m . p line )
                ( string_push_str m ` jumps into the scope of local '` )
                ( string_append m . ( vec_at [VarInfo] . f vars id ) name )
                ( string_push_char m 39 )
                ( __fail g . g line ( string_data m ) )
                ^
            } {}
            ( __patch g . p at pc )
            ? >= . p close 0 {
                ( vec_put [Ins] . g code . p close @ Ins { @ Op { Close } ( __close_from g nactive ) 0 0 0 } )
            } {}
            : ?Pending _gone ( vec_remove [Pending] . g gotos k )
        } { = k + k 1 }
    }
}

@ __undefined_gotos inout Gen g → v {
    ? > ( vec_len [Pending] . g gotos ) 0 {
        : Pending p ( vec_at [Pending] . g gotos 0 )
        : i line . p line
        : String m ( string_new )
        ? != 0 ( nurl_str_eq ( string_data . p name ) `break` ) {
            ( string_push_str m `break outside a loop at line ` )
        } {
            ( string_push_str m `no visible label '` )
            ( string_append m . p name )
            ( string_push_str m `' for <goto> at line ` )
        }
        ( string_push_int m line )
        ( __fail g line ( string_data m ) )
    } {}
}

// ── Expressions ─────────────────────────────────────────────────────

@ __numeral Expr e → Value {
    ?? e {
        EInt n → { ^ @ Value { Int n } }
        EFlt x → { ^ @ Value { Num x } }
        EUn x → {
            : Value v ( __numeral . x e )
            ?? . x op {
                UNeg → ?? v {
                    Int n → { ^ @ Value { Int - 0 n } }
                    Num y → { ? != y 0.0 { ^ @ Value { Num ~ y } } {} }
                    _ → {}
                }
                UBNot → ?? v {
                    Int n → { ^ @ Value { Int ~ n } }
                    _ → {}
                }
                _ → {}
            }
        }
        EBin x → {
            : i op ( __arith_of . x op )
            ? < op 0 { ^ @ Value { Nil } } {}
            : Value a ( __numeral . x l )
            ? ( is_nil a ) { ^ @ Value { Nil } } {}
            : Value c ( __numeral . x r )
            ^ ( __fold op a c )
        }
        _ → {}
    }
    ^ @ Value { Nil }
}

// Two numerals' result, nil where only the program may compute it.
@ __fold i op Value a Value c → Value {
    ?? ( num_pair a c ) {
        Ints x y → {
            ? & == y 0 | == op A_MOD == op A_IDIV { ^ @ Value { Nil } } {}
            : Value r ( arith_int op x y )
            ?? r { Num z → { ? | ( float_is_nan z ) == z 0.0 { ^ @ Value { Nil } } {} } _ → {} }
            ^ r
        }
        Floats x y → {
            ? ( is_bitop op ) { ^ @ Value { Nil } } {}
            : Value r ( arith_flt op x y )
            ?? r { Num z → { ? | ( float_is_nan z ) == z 0.0 { ^ @ Value { Nil } } {} } _ → {} }
            ^ r
        }
        NotNums → { ^ @ Value { Nil } }
    }
}

@ __arith_of BinOp op → i {
    ^ ?? op {
        BAdd → A_ADD
        BSub → A_SUB
        BMul → A_MUL
        BMod → A_MOD
        BPow → A_POW
        BDiv → A_DIV
        BIDiv → A_IDIV
        BBand → A_BAND
        BBor → A_BOR
        BBxor → A_BXOR
        BShl → A_SHL
        BShr → A_SHR
        _ → -1
    }
}

@ __is_multi Expr e → b { ^ ?? e { ECall _x → T EMethod _x → T EVararg → T _ → F } }

// A register that holds the value: a variable's own, or a new one.
@ __any inout Gen g FuncAst f Expr e → i {
    ?? e {
        ELocal id → { ? ! ( __is_captured f id ) { ^ ( __reg g id ) } {} }
        _ → {}
    }
    : i r ( __tmp g )
    ( __to g f e r )
    ^ r
}

// The first operand of an operation whose result goes to dst: in dst
// itself when nothing else is there, so that no register keeps a dead
// value.
@ __first inout Gen g FuncAst f Expr e i dst → i {
    ?? e {
        ELocal id → { ? ! ( __is_captured f id ) { ^ ( __reg g id ) } {} }
        _ → {}
    }
    ? ( __is_top g dst ) { ( __to g f e dst ) ^ dst } {}
    ^ ( __any g f e )
}

// The value into a register of its own, on top.
@ __push inout Gen g FuncAst f Expr e → i {
    : i r ( __tmp g )
    ( __to g f e r )
    ^ r
}

@ __load inout Gen g Value v i dst → v {
    ?? v {
        Int n → {
            : i _x ( __emit g @ Op { LoadI } dst n 0 0 )
        }
        _ → {
            : i k ( __konst g v )
            : i _x ( __emit g @ Op { LoadK } dst k 0 0 )
        }
    }
}

// Whether r is the top register and no variable's: it may hold parts of
// a value before the value is there.
@ __is_top Gen g i r → b { ^ & == r - . g free 1 >= r . g vars_end }

// The value into register dst. A register below the top may be a
// variable that the expression reads: it is written last.
@ __to inout Gen g FuncAst f Expr e i dst → v {
    : i mark . g free
    : b top ( __is_top g dst )
    ?? e {
        ENil → { : i _x ( __emit g @ Op { LoadNil } dst 1 0 0 ) }
        ETrue → { : i _x ( __emit g @ Op { LoadBool } dst 1 0 0 ) }
        EFalse → { : i _x ( __emit g @ Op { LoadBool } dst 0 0 0 ) }
        EInt n → { : i _x ( __emit g @ Op { LoadI } dst n 0 0 ) }
        EFlt x → { ( __load g @ Value { Num x } dst ) }
        EStr x → {
            : i k ( __kstr g x )
            : i _x ( __emit g @ Op { LoadK } dst k 0 0 )
        }
        EVararg → { : i _x ( __emit g @ Op { Vararg } dst 1 0 0 ) }
        ELocal id → {
            : i r ( __reg g id )
            ? ( __is_captured f id ) { : i _x ( __emit g @ Op { GetRef } dst r 0 0 ) } {
                ? != r dst { : i _x ( __emit g @ Op { Move } dst r 0 0 ) } {}
            }
        }
        EUp u → { : i _x ( __emit g @ Op { GetUp } dst u 0 0 ) }
        EIndex x → { ( __index g f x dst ) }
        EFunc x → {
            : i k ( __function g f x )
            : i _x ( __emit g @ Op { MkClosure } dst k 0 0 )
        }
        EBin x → { ( __binary g f e x dst ) }
        EUn x → { ( __unary g f e x dst ) }
        EParen x → { ( __to g f . x e dst ) }
        ECall _x → {
            : i r ? top dst ( __tmp g )
            ( __call g f e r 1 )
            ? != r dst { : i _x ( __emit g @ Op { Move } dst r 0 0 ) } {}
        }
        EMethod _x → {
            : i r ? top dst ( __tmp g )
            ( __call g f e r 1 )
            ? != r dst { : i _x ( __emit g @ Op { Move } dst r 0 0 ) } {}
        }
        ETable x → {
            : i r ? top dst ( __tmp g )
            ( __table g f x r )
            ? != r dst { : i _x ( __emit g @ Op { Move } dst r 0 0 ) } {}
        }
    }
    = . g free mark
}

: i MAX_INDEX 1000000000

@ __index inout Gen g FuncAst f IndexExpr x i dst → v {
    ?? . x key {
        EStr name → {
            : i k ( __kstr g name )
            ?? . x obj {
                EUp u → {
                    = . g line . x line
                    : i _x ( __emit g @ Op { GetTabUp } dst u k 0 )
                    ^
                }
                _ → {}
            }
            : i o ( __first g f . x obj dst )
            = . g line . x line
            : i _x ( __emit g @ Op { GetField } dst o k 0 )
        }
        EInt n → {
            : i o ( __first g f . x obj dst )
            = . g line . x line
            : i _x ( __emit g @ Op { GetInt } dst o n 0 )
        }
        _ → {
            : i o ( __first g f . x obj dst )
            : i k ( __any g f . x key )
            = . g line . x line
            : i _x ( __emit g @ Op { GetTab } dst o k 0 )
        }
    }
}

// The call's function goes to register r, the top one; `want` results
// come to r and on, all of them when it is negative.
@ __call inout Gen g FuncAst f Expr e i r i want → v {
    : ~ i first + r 1
    ?? e {
        ECall x → {
            ( __to g f . x f r )
            : i n ( __args g f . x args )
            = . g line . x line
            : i _x ( __emit g @ Op { Call } r n want 0 )
        }
        EMethod x → {
            : i o ( __any g f . x obj )
            = . g free + r 1
            : i _self ( __tmp g )
            : i k ( __kstr g . x name )
            = . g line . x line
            : i _y ( __emit g @ Op { SelfOp } r o k 0 )
            : i n ( __args g f . x args )
            = . g line . x line
            : i _x ( __emit g @ Op { Call } r ? < n 0 n + n 1 want 0 )
        }
        _ → {}
    }
    = . g free + r 1
    ? > want 1 { : i _x ( __tmps g - want 1 ) } {}
}

// The arguments on top, one register each; their number, or -1 when the
// last one gives as many as it has.
@ __args inout Gen g FuncAst f ( Vec Expr ) args → i {
    : i n ( vec_len [Expr] args )
    : ~ i k 0
    ~ < k n {
        : Expr e ( vec_at [Expr] args k )
        ? & == k - n 1 ( __is_multi e ) {
            ( __multi g f e -1 )
            ^ -1
        } {}
        : i _r ( __push g f e )
        = k + k 1
    }
    ^ n
}

// A call or `...` giving `want` values on top.
@ __multi inout Gen g FuncAst f Expr e i want → v {
    ?? e {
        EVararg → {
            : i r ( __tmps g ? > want 0 want 0 )
            : i _x ( __emit g @ Op { Vararg } r want 0 0 )
        }
        _ → {
            : i r ( __tmp g )
            ( __call g f e r want )
            ? == want 0 { = . g free r } {}
        }
    }
}

// Exactly `want` values on top out of a list of expressions.
@ __list inout Gen g FuncAst f ( Vec Expr ) vals i want → v {
    : i n ( vec_len [Expr] vals )
    : i base . g free
    : ~ i k 0
    ~ < k n {
        : Expr e ( vec_at [Expr] vals k )
        ? & == k - n 1 & ( __is_multi e ) < k want {
            ( __multi g f e - want k )
            ^
        } {}
        : i _r ( __push g f e )
        ? >= k want { = . g free + base want } {}
        = k + k 1
    }
    ? < n want {
        : i r ( __tmps g - want n )
        : i _x ( __emit g @ Op { LoadNil } r - want n 0 0 )
    } {}
}

: i FLUSH 50

@ __table inout Gen g FuncAst f TableExpr x i r → v {
    = . g line . x line
    : i at ( __emit g @ Op { NewTab } r 0 0 0 )
    : ~ i nitems 0
    : ~ i nfields 0
    : ~ i pending 0
    : i n ( vec_len [TableItem] . x items )
    : ~ i k 0
    ~ < k n {
        : TableItem it ( vec_at [TableItem] . x items k )
        ?? . it key {
            T key → {
                : i mark . g free
                = nfields + nfields 1
                ( __store_index g f r key . it val )
                = . g free mark
            }
            F → {
                ? & == k - n 1 ( __is_multi . it val ) {
                    ( __multi g f . it val -1 )
                    : i _x ( __emit g @ Op { SetList } r -1 nitems 0 )
                    = pending 0
                } {
                    : i _r ( __push g f . it val )
                    = pending + pending 1
                    ? == pending FLUSH {
                        : i _x ( __emit g @ Op { SetList } r pending nitems 0 )
                        = nitems + nitems pending
                        = pending 0
                        = . g free + r 1
                    } {}
                }
            }
        }
        = k + k 1
    }
    ? > pending 0 {
        : i _x ( __emit g @ Op { SetList } r pending nitems 0 )
        = nitems + nitems pending
    } {}
    = . g free + r 1
    ( vec_put [Ins] . g code at @ Ins { @ Op { NewTab } r nitems nfields 0 } )
}

// R[o][key] = val.
@ __store_index inout Gen g FuncAst f i o Expr key Expr val → v {
    ?? key {
        EStr name → {
            : i k ( __kstr g name )
            : i v ( __any g f val )
            : i _x ( __emit g @ Op { SetField } o k v 0 )
        }
        EInt n → {
            : i v ( __any g f val )
            : i _x ( __emit g @ Op { SetInt } o n v 0 )
        }
        _ → {
            : i k ( __any g f key )
            : i v ( __any g f val )
            : i _x ( __emit g @ Op { SetTab } o k v 0 )
        }
    }
}

@ __unary inout Gen g FuncAst f Expr e UnExpr x i dst → v {
    : Value c ( __numeral e )
    ? ! ( is_nil c ) { ( __load g c dst ) ^ } {}
    ?? . x op {
        UNot → {
            ? ( __is_logic . x e ) { ( __bool_value g f e dst ) ^ } {}
        }
        _ → {}
    }
    : i r ( __first g f . x e dst )
    = . g line . x line
    : Op op ?? . x op {
        UNeg → @ Op { Unm }
        UBNot → @ Op { BNot }
        UNot → @ Op { Not }
        ULen → @ Op { Len }
    }
    : i _x ( __emit g op dst r 0 0 )
}

@ __is_logic Expr e → b {
    ^ ?? e {
        EBin x → ?? . x op { BEq | BNe | BLt | BLe | BGt | BGe | BAnd | BOr → T _ → F }
        _ → F
    }
}

@ __bool_value inout Gen g FuncAst f Expr e i dst → v {
    : ( Vec i ) yes ( vec_new [i] )
    ( __cond g f e T yes )
    : i _x ( __emit g @ Op { LoadBool } dst 0 0 0 )
    : i over ( __emit g @ Op { Jmp } 0 0 0 0 )
    ( __patch_here g yes )
    : i _y ( __emit g @ Op { LoadBool } dst 1 0 0 )
    ( __patch g over ( __pc g ) )
}

@ __binary inout Gen g FuncAst f Expr e BinExpr x i dst → v {
    : Value c ( __numeral e )
    ? ! ( is_nil c ) { ( __load g c dst ) ^ } {}
    ?? . x op {
        BAnd → { ( __and_or g f x F dst ) ^ }
        BOr → { ( __and_or g f x T dst ) ^ }
        BConcat → { ( __concat g f x dst ) ^ }
        BEq | BNe | BLt | BLe | BGt | BGe → { ( __bool_value g f e dst ) ^ }
        _ → {}
    }
    : i op ( __arith_of . x op )
    : Value kr ( __numeral . x r )
    ? ! ( is_nil kr ) {
        : i a ( __first g f . x l dst )
        : i k ( __konst g kr )
        = . g line . x line
        : ?Op kop ( __op_k op )
        ?? kop {
            T o → { : i _x ( __emit g o dst a k 0 ) }
            F → { : i _x ( __emit g @ Op { ArithK } dst a k op ) }
        }
        ^
    } {}
    ? | == op A_ADD == op A_MUL {
        : Value kl ( __numeral . x l )
        ? ! ( is_nil kl ) {
            : i a ( __first g f . x r dst )
            : i k ( __konst g kl )
            = . g line . x line
            : i _x ( __emit g ? == op A_ADD @ Op { AddK } @ Op { MulK } dst a k 1 )
            ^
        } {}
    } {}
    : i a ( __first g f . x l dst )
    : i b2 ( __any g f . x r )
    = . g line . x line
    ?? ( __op_r op ) {
        T o → { : i _x ( __emit g o dst a b2 0 ) }
        F → { : i _x ( __emit g @ Op { Arith } dst a b2 op ) }
    }
}

@ __op_r i op → ?Op {
    ? == op A_ADD { ^ @ ?Op { T @ Op { Add } } } {}
    ? == op A_SUB { ^ @ ?Op { T @ Op { Sub } } } {}
    ? == op A_MUL { ^ @ ?Op { T @ Op { Mul } } } {}
    ? == op A_DIV { ^ @ ?Op { T @ Op { Div } } } {}
    ? == op A_MOD { ^ @ ?Op { T @ Op { Mod } } } {}
    ? == op A_IDIV { ^ @ ?Op { T @ Op { IDiv } } } {}
    ^ @ ?Op { F }
}

@ __op_k i op → ?Op {
    ? == op A_ADD { ^ @ ?Op { T @ Op { AddK } } } {}
    ? == op A_SUB { ^ @ ?Op { T @ Op { SubK } } } {}
    ? == op A_MUL { ^ @ ?Op { T @ Op { MulK } } } {}
    ? == op A_DIV { ^ @ ?Op { T @ Op { DivK } } } {}
    ? == op A_MOD { ^ @ ?Op { T @ Op { ModK } } } {}
    ? == op A_IDIV { ^ @ ?Op { T @ Op { IDivK } } } {}
    ^ @ ?Op { F }
}

// `l and r` (stop = F) and `l or r` (stop = T).
@ __and_or inout Gen g FuncAst f BinExpr x b stop i dst → v {
    : i r ? ( __is_top g dst ) dst ( __tmp g )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i own -1
    ?? . x l {
        ELocal id → { ? ! ( __is_captured f id ) { = own ( __reg g id ) } {} }
        _ → {}
    }
    ? >= own 0 {
        ( vec_push [i] out ( __emit g @ Op { TestSet } r own ? stop 1 0 0 ) )
    } {
        ( __to g f . x l r )
        ( vec_push [i] out ( __emit g @ Op { Test } r ? stop 1 0 0 0 ) )
    }
    ( __to g f . x r r )
    ( __patch_here g out )
    ? != r dst { : i _x ( __emit g @ Op { Move } dst r 0 0 ) } {}
}

// `a .. (b .. (c .. d))` is one instruction.
@ __concat inout Gen g FuncAst f BinExpr x i dst → v {
    // (The first operand goes where the result will, when nothing else is
    // there: a dead value must not stay behind in that register.)
    : i base ? ( __is_top g dst ) dst ( __tmp g )
    ( __to g f . x l base )
    : i n + 1 ( __concat_rest g f . x r )
    = . g line . x line
    : i _x ( __emit g @ Op { Concat } dst base n 0 )
}

@ __concat_rest inout Gen g FuncAst f Expr e → i {
    ?? e {
        EBin x → {
            ?? . x op {
                BConcat → {
                    : i _r ( __push g f . x l )
                    ^ + 1 ( __concat_rest g f . x r )
                }
                _ → {}
            }
        }
        _ → {}
    }
    : i _r ( __push g f e )
    ^ 1
}

// Jump when the truth of the expression is `want`; the jumps go to
// `out`, to be given their place.
@ __cond inout Gen g FuncAst f Expr e b want ( Vec i ) out → v {
    : i mark . g free
    : i w ? want 1 0
    ?? e {
        ENil | EFalse → { ? ! want { ( vec_push [i] out ( __emit g @ Op { Jmp } 0 0 0 0 ) ) } {} ^ }
        ETrue → { ? want { ( vec_push [i] out ( __emit g @ Op { Jmp } 0 0 0 0 ) ) } {} ^ }
        EUn x → {
            ?? . x op {
                UNot → { ( __cond g f . x e ! want out ) ^ }
                _ → {}
            }
        }
        EParen x → { ? ! ( __is_multi . x e ) { ( __cond g f . x e want out ) ^ } {} }
        EBin x → {
            ?? . x op {
                BAnd → {
                    ? want {
                        : ( Vec i ) skip ( vec_new [i] )
                        ( __cond g f . x l F skip )
                        ( __cond g f . x r T out )
                        ( __patch_here g skip )
                    } {
                        ( __cond g f . x l F out )
                        ( __cond g f . x r F out )
                    }
                    ^
                }
                BOr → {
                    ? want {
                        ( __cond g f . x l T out )
                        ( __cond g f . x r T out )
                    } {
                        : ( Vec i ) skip ( vec_new [i] )
                        ( __cond g f . x l T skip )
                        ( __cond g f . x r F out )
                        ( __patch_here g skip )
                    }
                    ^
                }
                BEq | BNe | BLt | BLe | BGt | BGe → {
                    ( vec_push [i] out ( __compare g f x w ) )
                    = . g free mark
                    ^
                }
                _ → {}
            }
        }
        _ → {}
    }
    : i r ( __any g f e )
    ( vec_push [i] out ( __emit g @ Op { Test } r w 0 0 ) )
    = . g free mark
}

@ __eq_const inout Gen g Expr e → i {
    ?? e {
        ENil → { ^ ( __konst_nil g ) }
        ETrue → { ^ ( __konst g @ Value { Bool T } ) }
        EFalse → { ^ ( __konst g @ Value { Bool F } ) }
        EStr x → { ^ ( __kstr g x ) }
        _ → {}
    }
    : Value v ( __numeral e )
    ? ( is_nil v ) { ^ -1 } {}
    ^ ( __konst g v )
}

@ __konst_nil inout Gen g → i {
    ( vec_push [Value] . g ks @ Value { Nil } )
    ^ - ( vec_len [Value] . g ks ) 1
}

// One comparison that jumps when it is `w`.
@ __compare inout Gen g FuncAst f BinExpr x i w → i {
    : i line . x line
    ?? . x op {
        BEq | BNe → {
            : i ww ?? . x op { BNe → - 1 w _ → w }
            : i kr ( __eq_const g . x r )
            ? >= kr 0 {
                : i a ( __any g f . x l )
                = . g line line
                ^ ( __emit g @ Op { EqK } a kr ww 0 )
            } {}
            : i kl ( __eq_const g . x l )
            ? >= kl 0 {
                : i a ( __any g f . x r )
                = . g line line
                ^ ( __emit g @ Op { EqK } a kl ww 0 )
            } {}
            : i a ( __any g f . x l )
            : i c ( __any g f . x r )
            = . g line line
            ^ ( __emit g @ Op { Eq } a c ww 0 )
        }
        _ → {}
    }
    : Value vr ( __numeral . x r )
    ? ! ( is_nil vr ) {
        : i a ( __any g f . x l )
        : i k ( __konst g vr )
        = . g line line
        : Op op ?? . x op {
            BLt → @ Op { LtK }
            BLe → @ Op { LeK }
            BGt → @ Op { GtK }
            _ → @ Op { GeK }
        }
        ^ ( __emit g op a k w 0 )
    } {}
    : Value vl ( __numeral . x l )
    ? ! ( is_nil vl ) {
        : i a ( __any g f . x r )
        : i k ( __konst g vl )
        = . g line line
        : Op op ?? . x op {
            BLt → @ Op { GtK }
            BLe → @ Op { GeK }
            BGt → @ Op { LtK }
            _ → @ Op { LeK }
        }
        // d is the target; the operands' order is told by the op.
        ^ ( __emit g op a k w 0 )
    } {}
    : i a ( __any g f . x l )
    : i c ( __any g f . x r )
    = . g line line
    ?? . x op {
        BLt → { ^ ( __emit g @ Op { Lt } a c w 0 ) }
        BLe → { ^ ( __emit g @ Op { Le } a c w 0 ) }
        BGt → { ^ ( __emit g @ Op { Lt } c a w 0 ) }
        _ → { ^ ( __emit g @ Op { Le } c a w 0 ) }
    }
}

// ── Statements ──────────────────────────────────────────────────────

@ __block inout Gen g FuncAst f Block x → v {
    : Scope sc ( __enter g )
    ( __stats g f x sc F )
    ( __leave g sc )
}

// Whether only labels and empty statements follow statement k.
@ __nothing_after Block x i k → b {
    : ~ i j + k 1
    ~ < j ( vec_len [Stat] . x stats ) {
        ?? ( vec_at [Stat] . x stats j ) { SLabel _l → {} _ → { ^ F } }
        = j + j 1
    }
    ^ T
}

@ __stats inout Gen g FuncAst f Block x Scope sc b until → v {
    : ~ i k 0
    ~ < k ( vec_len [Stat] . x stats ) {
        : Stat st ( vec_at [Stat] . x stats k )
        ?? st {
            SLabel l → {
                : b last & ! until ( __nothing_after x k )
                ( __label g f . l name . l line . sc gotos last . sc active )
            }
            _ → { ( __stat g f st ) }
        }
        = k + k 1
    }
}

// The end of a loop: `break` comes here.
@ __loop_end inout Gen g FuncAst f i first_goto → v {
    : String name ( string_from `break` )
    ( __resolve g f name ( vec_len [i] . g active ) first_goto )
}

@ __stat inout Gen g FuncAst f Stat st → v {
    ?? st {
        SLocal x → { ( __local g f x ) }
        SAssign x → { ( __assign g f x ) }
        SCall x → {
            = . g line . x line
            : i mark . g free
            ( __multi g f . x call 0 )
            = . g free mark
        }
        SDo x → { ( __block g f x ) }
        SWhile x → {
            : i gotos ( vec_len [Pending] . g gotos )
            = . g line . x line
            : i enter ( __emit g @ Op { Jmp } 0 0 0 0 )
            : i start ( __pc g )
            ( __block g f . x body )
            ( __patch g enter ( __pc g ) )
            = . g line . x line
            : ( Vec i ) again ( vec_new [i] )
            ( __cond g f . x cond T again )
            ~ at again { ( __patch g at start ) }
            ( __loop_end g f gotos )
        }
        SRepeat x → { ( __repeat g f x ) }
        SIf x → { ( __if g f x ) }
        SForNum x → { ( __for_num g f x ) }
        SForIn x → { ( __for_in g f x ) }
        SLocalFunc x → {
            = . g line . x line
            : i r ( __tmp g )
            ? ( __is_captured f . x var ) {
                : i _n ( __emit g @ Op { LoadNil } r 1 0 0 )
                ( __open g f . x var r )
                : i k ( __function g f . x f )
                : i t ( __tmp g )
                : i _c ( __emit g @ Op { MkClosure } t k 0 0 )
                : i _s ( __emit g @ Op { SetRef } r t 0 0 )
                = . g free t
            } {
                : i k ( __function g f . x f )
                : i _c ( __emit g @ Op { MkClosure } r k 0 0 )
                ( __open g f . x var r )
            }
        }
        SReturn x → { ( __return g f x ) }
        SBreak line → {
            = . g line line
            : String name ( string_from `break` )
            ( __goto g name line )
        }
        SGoto x → {
            = . g line . x line
            ( __goto g . x name . x line )
        }
        SLabel _x → {}
    }
}

@ __local inout Gen g FuncAst f LocalStat x → v {
    = . g line . x line
    : i base . g free
    : i n ( vec_len [i] . x vars )
    ( __list g f . x vals n )
    = . g free + base n
    : ~ i k 0
    ~ < k n {
        : i id ( vec_at [i] . x vars k )
        ?? . ( vec_at [VarInfo] . f vars id ) attrib {
            ToClose → {
                = . g line . x line
                : i _x ( __emit g @ Op { Tbc } + base k 0 0 0 )
                = . g tbcs + . g tbcs 1
            }
            _ → {}
        }
        = k + k 1
    }
    = k 0
    ~ < k n {
        ( __open g f ( vec_at [i] . x vars k ) + base k )
        = k + k 1
    }
}

// Where an assignment stores: a variable, or a table and a key already
// in registers.
: | Place {
    PReg i
    PRef i
    PUp i
    PUpField i i
    PField i i
    PInt i i
    PTab i i
}

@ __place inout Gen g FuncAst f Expr e b copy → Place {
    ?? e {
        ELocal id → {
            : i r ( __reg g id )
            ^ ? ( __is_captured f id ) @ Place { PRef r } @ Place { PReg r }
        }
        EUp u → { ^ @ Place { PUp u } }
        EIndex x → {
            ?? . x key {
                EStr name → {
                    : i k ( __kstr g name )
                    ?? . x obj {
                        EUp u → { ? ! copy { ^ @ Place { PUpField u k } } {} }
                        _ → {}
                    }
                    : i o ? copy ( __push g f . x obj ) ( __any g f . x obj )
                    ^ @ Place { PField o k }
                }
                EInt n → {
                    : i o ? copy ( __push g f . x obj ) ( __any g f . x obj )
                    ^ @ Place { PInt o n }
                }
                _ → {
                    : i o ? copy ( __push g f . x obj ) ( __any g f . x obj )
                    : i k ? copy ( __push g f . x key ) ( __any g f . x key )
                    ^ @ Place { PTab o k }
                }
            }
        }
        _ → { ^ @ Place { PReg 0 } }
    }
}

@ __store inout Gen g Place p i v → v {
    ?? p {
        PReg r → { ? != r v { : i _x ( __emit g @ Op { Move } r v 0 0 ) } {} }
        PRef r → { : i _x ( __emit g @ Op { SetRef } r v 0 0 ) }
        PUp u → { : i _x ( __emit g @ Op { SetUp } u v 0 0 ) }
        PUpField u k → { : i _x ( __emit g @ Op { SetTabUp } u k v 0 ) }
        PField o k → { : i _x ( __emit g @ Op { SetField } o k v 0 ) }
        PInt o n → { : i _x ( __emit g @ Op { SetInt } o n v 0 ) }
        PTab o k → { : i _x ( __emit g @ Op { SetTab } o k v 0 ) }
    }
}

@ __assign inout Gen g FuncAst f AssignStat x → v {
    = . g line . x line
    : i mark . g free
    : i n ( vec_len [Expr] . x targets )
    ? & == n 1 == 1 ( vec_len [Expr] . x vals ) {
        : Expr t ( vec_at [Expr] . x targets 0 )
        : Expr val ( vec_at [Expr] . x vals 0 )
        : Place p ( __place g f t F )
        ?? p {
            PReg r → { ( __to g f val r ) }
            _ → {
                : i r ( __any g f val )
                = . g line . x end
                ( __store g p r )
            }
        }
        = . g free mark
        ^
    } {}
    // A variable that this statement assigns may be the table or the key
    // of another target, which is the value it has now.
    : ~ b copy F
    ~ t . x targets { ?? t { ELocal _id → { = copy T } EUp _u → { = copy T } _ → {} } }
    : ( Vec Place ) places ( vec_new [Place] )
    ~ t . x targets { ( vec_push [Place] places ( __place g f t copy ) ) }
    : i base . g free
    ( __list g f . x vals n )
    = . g free + base n
    = . g line . x end
    : ~ i k - n 1
    ~ >= k 0 {
        ( __store g ( vec_at [Place] places k ) + base k )
        = k - k 1
    }
    = . g free mark
}

@ __if inout Gen g FuncAst f IfStat x → v {
    : ( Vec i ) ends ( vec_new [i] )
    : i n ( vec_len [Expr] . x conds )
    : i nb ( vec_len [Block] . x blocks )
    : ~ i k 0
    ~ < k n {
        = . g line ( vec_at [i] . x lines k )
        : ( Vec i ) next ( vec_new [i] )
        ( __cond g f ( vec_at [Expr] . x conds k ) F next )
        // The last test belongs to the line of its `then`.
        ?? . ( vec_at [Ins] . g code - ( __pc g ) 1 ) op {
            Test → { ( vec_put [i] . g lines - ( __pc g ) 1 ( vec_at [i] . x thens k ) ) }
            _ → {}
        }
        ( __block g f ( vec_at [Block] . x blocks k ) )
        ? < + k 1 nb { ( vec_push [i] ends ( __emit g @ Op { Jmp } 0 0 0 0 ) ) } {}
        ( __patch_here g next )
        = k + k 1
    }
    ? > nb n { ( __block g f ( vec_at [Block] . x blocks n ) ) } {}
    ( __patch_here g ends )
}

@ __repeat inout Gen g FuncAst f WhileStat x → v {
    : i gotos ( vec_len [Pending] . g gotos )
    : i start ( __pc g )
    : Scope sc ( __enter g )
    ( __stats g f . x body sc T )
    = . g line . x end_line
    ? > . g tbcs . sc tbcs {
        : ( Vec i ) done ( vec_new [i] )
        ( __cond g f . x cond T done )
        : i _c ( __emit g @ Op { Close } . sc free 0 0 0 )
        : i _j ( __emit g @ Op { Jmp } 0 0 0 start )
        ( __patch_here g done )
        ( __leave g sc )
    } {
        : ( Vec i ) again ( vec_new [i] )
        ( __cond g f . x cond F again )
        ~ at again { ( __patch g at start ) }
        ( __leave g sc )
    }
    ( __loop_end g f gotos )
}

@ __for_num inout Gen g FuncAst f ForNumStat x → v {
    : i gotos ( vec_len [Pending] . g gotos )
    = . g line . x line
    : i base ( __push g f . x from )
    : i _to ( __push g f . x to )
    ?? . x step {
        T e → { : i _s ( __push g f e ) }
        F → { : i s ( __tmp g ) : i _x ( __emit g @ Op { LoadI } s 1 0 0 ) }
    }
    = . g line . x line
    : i hid ( __hidden g base 3 )
    : i prep ( __emit g @ Op { ForPrep } base 0 0 0 )
    : i start ( __pc g )
    : Scope sc ( __enter g )
    : i r ( __tmp g )
    ( __open g f . x var r )
    ( __block g f . x body )
    ( __leave g sc )
    = . g line . x line
    ( __patch g prep + 1 ( __emit g @ Op { ForLoop } base 0 0 start ) )
    ( __hidden_end g hid 3 )
    = . g free base
    ( __loop_end g f gotos )
}

@ __for_in inout Gen g FuncAst f ForInStat x → v {
    : i gotos ( vec_len [Pending] . g gotos )
    = . g line . x line
    : i base . g free
    ( __list g f . x vals 4 )
    = . g free + base 4
    = . g line . x line
    : i hid ( __hidden g base 4 )
    : i _t ( __emit g @ Op { Tbc } + base 3 0 0 0 )
    = . g tbcs + . g tbcs 1
    : i enter ( __emit g @ Op { Jmp } 0 0 0 0 )
    : i start ( __pc g )
    : Scope sc ( __enter g )
    : i n ( vec_len [i] . x vars )
    : i first ( __tmps g ? < n 3 3 n )
    = . g free + first n
    : ~ i k 0
    ~ < k n {
        ( __open g f ( vec_at [i] . x vars k ) + first k )
        = k + k 1
    }
    ( __block g f . x body )
    ( __leave g sc )
    ( __patch g enter ( __pc g ) )
    = . g line . x line
    : i _c ( __emit g @ Op { TForCall } base n 0 0 )
    : i _l ( __emit g @ Op { TForLoop } base 0 0 start )
    ( __loop_end g f gotos )
    : i _x ( __emit g @ Op { Close } + base 3 0 0 0 )
    ( __hidden_end g hid 4 )
    = . g tbcs - . g tbcs 1
    = . g free base
}

@ __return inout Gen g FuncAst f ReturnStat x → v {
    = . g line . x line
    : i mark . g free
    : i n ( vec_len [Expr] . x vals )
    : i c ? > . g tbcs 0 1 0
    ? & == n 0 == c 0 { : i _x ( __emit g @ Op { Return0 } 0 0 0 0 ) ^ } {}
    ? & == n 1 == c 0 {
        : Expr e ( vec_at [Expr] . x vals 0 )
        ? ! ( __is_multi e ) {
            : i r ( __any g f e )
            : i _x ( __emit g @ Op { Return1 } r 0 0 0 )
            = . g free mark
            ^
        } {}
        ?? e {
            EVararg → {}
            _ → {
                : i r ( __tmp g )
                ( __call g f e r -1 )
                : i at - ( __pc g ) 1
                : Ins q ( vec_at [Ins] . g code at )
                ( vec_put [Ins] . g code at @ Ins { @ Op { TailCall } . q a . q b -1 0 } )
                // (For a callee that is no Lua function.)
                : i _x ( __emit g @ Op { Return } r -1 0 0 )
                = . g free mark
                ^
            }
        }
    } {}
    : i base . g free
    : i k ( __args g f . x vals )
    = . g line . x line
    : i _x ( __emit g @ Op { Return } base k c 0 )
    = . g free mark
}

// ── Functions ───────────────────────────────────────────────────────

// The compiled inner function's place in `protos`.
@ __function inout Gen g FuncAst f FuncAst inner → i {
    ?? ( gen_function inner . g source . g short ) {
        T p → {
            // What it takes from this function is in a register now.
            : ( Vec UpDesc ) ups . ( rc_get [Proto] p ) ups
            : ~ i k 0
            ~ < k ( vec_len [UpDesc] ups ) {
                : UpDesc u ( vec_at [UpDesc] ups k )
                ? . u in_stack {
                    ( vec_put [UpDesc] ups k @ UpDesc { ( string_clone . u name ) T ( __reg g . u idx ) } )
                } {}
                = k + k 1
            }
            ( vec_push [( Rc Proto )] . g protos p )
        }
        F e → {
            ?? . g err { T _old → {} F → { = . g err @ ?String { T e } } }
        }
    }
    = . g line . inner last_line
    ^ - ( vec_len [( Rc Proto )] . g protos ) 1
}

@ gen_function FuncAst f ( Rc LStr ) source ( Rc LStr ) short → !( Rc Proto ) String {
    : ~ Gen g @ Gen {
        ( vec_new [Ins] ) ( vec_new [i] ) ( vec_new [Value] ) ( tab_new 0 0 ) ( tab_new 0 0 )
        ( vec_new [( Rc Proto )] ) ( vec_new [LocVar] )
        ( vec_zeroed [i] ( vec_len [VarInfo] . f vars ) ) ( vec_new [i] ) ( vec_new [Label] ) ( vec_new [Pending] )
        ( rc_clone [LStr] source ) ( rc_clone [LStr] short ) 0 0 2 0 . f line @ ?String { F }
    }
    : i base ( __tmps g . f nparams )
    : ~ i k 0
    ~ < k . f nparams { ( __open g f k + base k ) = k + k 1 }
    : Scope sc ( __enter g )
    ( __stats g f . f body sc F )
    = . g line . f last_line
    : i _x ( __emit g ? > . g tbcs 0 @ Op { Return } @ Op { Return0 } . g free 0 1 0 )
    ( __undefined_gotos g )
    ( __shut g 0 )
    ?? . g err {
        T e → { ^ @ !( Rc Proto ) String { F ( string_clone e ) } }
        F → {}
    }
    ^ @ !( Rc Proto ) String { T ( rc_new [Proto] @ Proto {
            . g code . g ks . g protos ( vec_clone [UpDesc] . f ups ) . g lines . g locs . g source . g short
            . f nparams . f vararg + . g nregs 1 . f line . f last_line
        } ) }
}
