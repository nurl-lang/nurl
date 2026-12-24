// dbglib.nu — the debug library, and what it knows of the running calls.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`
$ `code.nu`
$ `vm.nu`

// ── Names of calls ──────────────────────────────────────────────────

@ __event_text Ins q → s {
    ^ ?? . q op {
        GetTabUp | GetTab | GetField | GetInt | SelfOp → `index`
        SetTabUp | SetTab | SetField | SetInt → `newindex`
        Add | AddK → `add`
        Sub | SubK → `sub`
        Mul | MulK → `mul`
        Div | DivK → `div`
        Mod | ModK → `mod`
        IDiv | IDivK → `idiv`
        Arith | ArithK → ? == . q d A_POW `pow` ? == . q d A_BAND `band` ? == . q d A_BOR `bor` ? == . q d A_BXOR `bxor` ? == . q d A_SHL `shl` `shr`
        Unm → `unm`
        BNot → `bnot`
        Len → `len`
        Concat → `concat`
        Eq → `eq`
        Lt | LtK | GtK → `lt`
        Le | LeK | GeK → `le`
        Return | Close → `close`
        _ → `?`
    }
}

// How the function above frame k - 1 was called, by the code that called
// it: k is a frame, or the number of frames for the library function that
// runs.
@ call_name Coroutine co i k → VarName {
    : ~ i f - k 1
    : ~ b mm F
    ? & < k ( co_get co CO_DEPTH ) & == K_LUA ( frame_get co k F_KIND ) == IN_HOOK ( frame_get co k F_Z ) {
        ^ @ VarName { `hook` ( string_from `?` ) }
    } {}
    ? & < k ( co_get co CO_DEPTH ) & == K_LUA ( frame_get co k F_KIND ) == IN_GC ( frame_get co k F_Z ) {
        ^ @ VarName { `metamethod` ( string_from `__gc` ) }
    } {}
    ? < f 0 { ^ @ VarName { `` ( string_new ) } } {}
    ? & < k ( co_get co CO_DEPTH ) & == K_LUA ( frame_get co k F_KIND ) != 0 ( frame_get co k F_Z ) {
        // (A tail call: its caller is gone.)
        ^ @ VarName { `` ( string_new ) }
    } {}
    : i kind ( frame_get co f F_KIND )
    ? | == kind K_STORE | == kind K_JUMP | == kind K_VOID == kind K_CONCAT { = mm T = f - f 1 } {}
    ? | < f 0 != K_LUA ( frame_get co f F_KIND ) { ^ @ VarName { `` ( string_new ) } } {}
    : ( Rc Closure ) c ( frame_closure co f )
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
    : ~ i pc - ( frame_get co f F_PC ) 1
    // (A Return or a Close that waits for a `__close` is to run again.)
    ? & mm == kind K_VOID {
        ?? . ( vec_at [Ins] . p code ? < + pc 1 ( vec_len [Ins] . p code ) + pc 1 pc ) op {
            Return | Close → { = pc + pc 1 }
            _ → {}
        }
    } {}
    ? | < pc 0 >= pc ( vec_len [Ins] . p code ) { ^ @ VarName { `` ( string_new ) } } {}
    : Ins q ( vec_at [Ins] . p code pc )
    ? mm { ^ @ VarName { `metamethod` ( string_from ( __event_text q ) ) } } {}
    ?? . q op {
        Call | TailCall → { ^ ( reg_name p . q a pc ) }
        TForCall → { ^ @ VarName { `for iterator` ( string_from `for iterator` ) } }
        _ → { ^ @ VarName { `` ( string_new ) } }
    }
}

// A function's name in the loaded libraries, `string.rep`; empty when it
// has none.
@ global_name Vm vm Value f → String {
    : Table loaded ( rc_get [Table] . vm loaded )
    : ~ i p ( tab_scan loaded 0 )
    ~ >= p 0 {
        ?? ( tab_val_at loaded p ) {
            Tab t → {
                : Table lib ( rc_get [Table] t )
                : ~ i q ( tab_scan lib 0 )
                ~ >= q 0 {
                    ? ( raw_same ( tab_val_at lib q ) f ) {
                        ?? ( tab_key_at lib q ) {
                            Str k → {
                                ?? ( tab_key_at loaded p ) {
                                    Str m → {
                                        : String o ( string_new )
                                        : String mt . ( rc_get [LStr] m ) text
                                        ? == 0 ( nurl_str_eq ( string_data mt ) `_G` ) {
                                            ( string_append o mt )
                                            ( string_push_char o 46 )
                                        } {}
                                        ( string_append o . ( rc_get [LStr] k ) text )
                                        ^ o
                                    }
                                    _ → {}
                                }
                            }
                            _ → {}
                        }
                    } {}
                    = q ( tab_scan lib + q 1 )
                }
            }
            _ → {}
        }
        = p ( tab_scan loaded + p 1 )
    }
    ^ ( string_new )
}

// ── traceback ───────────────────────────────────────────────────────

@ __frame_function Coroutine co i f → Value {
    : i kind ( frame_get co f F_KIND )
    ? == kind K_PCALL {
        // (The program's own call is not `xpcall`'s.)
        ?? ( slot co ( frame_get co f F_Z ) ) {
            Nat h → { ? == # i h # i @ Fn { LuaMessage } { ^ @ Value { Nil } } {} }
            _ → {}
        }
        ^ @ Value { Nat ? > ( frame_get co f F_Z ) 0 @ Fn { XPCall } @ Fn { PCall } }
    } {}
    : i at ? == kind K_LUA - ( frame_get co f F_BASE ) 1 ( frame_get co f F_BASE )
    ^ ( mem_dup ( slot co at ) )
}

@ __push_function Vm vm Coroutine co i f String o → v {
    : Value fv ( __frame_function co f )
    : String g ( global_name vm fv )
    : ~ VarName n ( call_name co f )
    ?? fv {
        Fun c → {
            // (`dofile` gives its place to the chunk.)
            ? == 0 . ( rc_get [Proto] . ( rc_get [Closure] c ) proto ) line { = n @ VarName { `` ( string_new ) } } {}
        }
        _ → {}
    }
    ? > ( string_len g ) 0 {
        ( string_push_str o `function '` )
        ( string_append o g )
        ( string_push_char o 39 )
        ^
    } {}
    ? > ( nurl_str_len . n kind ) 0 {
        ( string_push_str o . n kind )
        ( string_push_str o ` '` )
        ( string_append o . n name )
        ( string_push_char o 39 )
        ^
    } {}
    ?? fv {
        Fun c → {
            : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
            ? == . p line 0 { ( string_push_str o `main chunk` ) ^ } {}
            ( string_push_str o `function <` )
            ( string_append o . ( rc_get [LStr] . p short ) text )
            ( string_push_char o 58 )
            ( string_push_int o . p line )
            ( string_push_char o 62 )
        }
        _ → { ( string_push_char o 63 ) }
    }
}

// The frames that count as levels, from the top.
@ level_frames Coroutine co → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i k - ( co_get co CO_DEPTH ) 1
    ~ >= k 0 {
        : i kind ( frame_get co k F_KIND )
        ? | == kind K_LUA | == kind K_PCALL == kind K_NATIVE { ( vec_push [i] out k ) } {}
        = k - k 1
    }
    ^ out
}

@ traceback Vm vm Coroutine co i skip String o → v {
    ( string_push_str o `stack traceback:` )
    : ( Vec i ) fs ( level_frames co )
    : i n ( vec_len [i] fs )
    : ~ i k skip
    ~ < k n {
        ? & == - k skip 10 > - n k 12 {
            // (PUC Lua counts one level less than it leaves out.)
            : i cut - - n k 11
            ( string_push_str o `\n\t...\t(skipping ` )
            ( string_push_int o - cut 1 )
            ( string_push_str o ` levels)` )
            = k + k cut
        } {}
        : i f ( vec_at [i] fs k )
        ? == K_LUA ( frame_get co f F_KIND ) {
            : ( Rc Closure ) c ( frame_closure co f )
            : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
            ( string_push_str o `\n\t` )
            ( string_append o . ( rc_get [LStr] . p short ) text )
            ( string_push_char o 58 )
            ? > ( vec_len [i] . p lines ) 0 {
                ( string_push_int o ( frame_line co f ) )
                ( string_push_char o 58 )
            } {}
            ( string_push_str o ` in ` )
            ( __push_function vm co f o )
            ? == 1 ( frame_get co f F_Z ) { ( string_push_str o `\n\t(...tail calls...)` ) } {}
        } {
            ( string_push_str o `\n\t[C]: in ` )
            ( __push_function vm co f o )
        }
        = k + k 1
    }
}

// ── getinfo ─────────────────────────────────────────────────────────

@ __set Table t s k Value v → v { ( tab_set t ( str_lit k ) v ) }

@ __active_lines Proto p → Value {
    : ( Rc Table ) t ( tab_new 0 0 )
    // The boxes made for captured parameters are on no line.
    : ~ i k 0
    ~ & < k ( vec_len [Ins] . p code ) ?? . ( vec_at [Ins] . p code k ) op { MkRef → T _ → F } { = k + k 1 }
    ~ < k ( vec_len [i] . p lines ) {
        ( tab_set_int ( rc_get [Table] t ) ( vec_at [i] . p lines k ) @ Value { Bool T } )
        = k + k 1
    }
    ^ @ Value { Tab t }
}

// What is known of a function, and of frame f when it is not negative
// (the number of frames: the library function that runs).
@ __info Vm vm Coroutine co Value fv i f String what ( Rc Table ) rt → v {
    : Table r ( rc_get [Table] rt )
    : ~ i k 0
    ~ < k ( string_len what ) {
        : i c ( string_get what k )
        ? == c 83 {
            ?? fv {
                Fun cl → {
                    : Proto p ( rc_get [Proto] . ( rc_get [Closure] cl ) proto )
                    ( __set r `source` @ Value { Str ( rc_clone [LStr] . p source ) } )
                    ( __set r `short_src` @ Value { Str ( rc_clone [LStr] . p short ) } )
                    ( __set r `linedefined` @ Value { Int . p line } )
                    ( __set r `lastlinedefined` @ Value { Int ? == . p line 0 -1 . p last_line } )
                    ( __set r `what` ( str_lit ? == . p line 0 `main` `Lua` ) )
                }
                _ → {
                    ( __set r `source` ( str_lit `=[C]` ) )
                    ( __set r `short_src` ( str_lit `[C]` ) )
                    ( __set r `linedefined` @ Value { Int -1 } )
                    ( __set r `lastlinedefined` @ Value { Int -1 } )
                    ( __set r `what` ( str_lit `C` ) )
                }
            }
        } {}
        ? == c 108 {
            : ~ i line -1
            ? & >= f 0 < f ( co_get co CO_DEPTH ) {
                ? == K_LUA ( frame_get co f F_KIND ) { = line ( frame_line co f ) } {}
            } {}
            ( __set r `currentline` @ Value { Int line } )
        } {}
        ? == c 117 {
            ?? fv {
                Fun cl → {
                    : Proto p ( rc_get [Proto] . ( rc_get [Closure] cl ) proto )
                    ( __set r `nups` @ Value { Int ( vec_len [( Rc Value )] . ( rc_get [Closure] cl ) ups ) } )
                    ( __set r `nparams` @ Value { Int . p nparams } )
                    ( __set r `isvararg` @ Value { Bool . p vararg } )
                }
                NatC cl → {
                    ( __set r `nups` @ Value { Int ( vec_len [Value] . ( rc_get [NatClosure] cl ) ups ) } )
                    ( __set r `nparams` @ Value { Int 0 } )
                    ( __set r `isvararg` @ Value { Bool T } )
                }
                _ → {
                    ( __set r `nups` @ Value { Int 0 } )
                    ( __set r `nparams` @ Value { Int 0 } )
                    ( __set r `isvararg` @ Value { Bool T } )
                }
            }
        } {}
        ? == c 110 {
            : VarName n ? >= f 0 ( call_name co f ) @ VarName { `` ( string_new ) }
            ( __set r `namewhat` ( str_lit . n kind ) )
            ? > ( nurl_str_len . n kind ) 0 { ( __set r `name` ( str_of ( string_clone . n name ) ) ) } {}
        } {}
        ? == c 116 {
            : ~ b tail F
            ? & >= f 0 < f ( co_get co CO_DEPTH ) {
                = tail & == K_LUA ( frame_get co f F_KIND ) == 1 ( frame_get co f F_Z )
            } {}
            ( __set r `istailcall` @ Value { Bool tail } )
        } {}
        ? == c 114 {
            ( __set r `ftransfer` @ Value { Int ( vec_at [i] . co hook HK_FTRANSFER ) } )
            ( __set r `ntransfer` @ Value { Int ( vec_at [i] . co hook HK_NTRANSFER ) } )
        } {}
        ? == c 102 { ( __set r `func` ( mem_dup fv ) ) } {}
        ? == c 76 {
            ?? fv {
                Fun cl → { ( __set r `activelines` ( __active_lines ( rc_get [Proto] . ( rc_get [Closure] cl ) proto ) ) ) }
                _ → {}
            }
        } {}
        = k + k 1
    }
}

@ __valid_what String w → b {
    : ~ i k 0
    ~ < k ( string_len w ) {
        : i c ( string_get w k )
        ? ! | | == c 83 == c 108 | | == c 117 == c 110 | | == c 114 == c 102 | == c 76 == c 116 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The optional thread argument: 1 when there is one, and it.
: Target { i shift ( Rc Coroutine ) t }

@ __target Vm vm Coroutine co i b i n → Target {
    ?? ( arg co b n 1 ) {
        Co x → { ^ @ Target { 1 ( rc_clone [Coroutine] x ) } }
        _ → { ^ @ Target { 0 ( rc_clone [Coroutine] ( vec_at [( Rc Coroutine )] . vm running - ( vec_len [( Rc Coroutine )] . vm running ) 1 ) ) } }
    }
}

// The frame of a level of a coroutine; -1 past the end, and -2 for level
// 0, the library function that runs.
@ __at_level Coroutine co i level b other → i {
    ? < level 0 { ^ -1 } {}
    ? & == level 0 ! other { ^ -2 } {}
    ^ ( level_frame co ? other + level 1 level )
}

@ __getinfo inout Vm vm Coroutine co i b i n → !Ret Value {
    : Target g ( __target vm co b n )
    : i sh . g shift
    : Coroutine tc ( rc_get [Coroutine] . g t )
    : ~ String what ( string_from `flnSrutL` )
    ? ! ( is_nil ( arg co b n + sh 2 ) ) {
        : ( Rc LStr ) x \ ( arg_str vm co b n + sh 2 )
        = what ( string_clone . ( rc_get [LStr] x ) text )
    } {}
    ? ! ( __valid_what what ) { ^ ( arg_error [Ret] vm co + sh 2 `invalid option` ) } {}
    : Value v ( mem_dup ( arg co b n + sh 1 ) )
    : ( Rc Table ) r ( tab_new 0 8 )
    ? ( is_function v ) {
        ( __info vm tc v -1 what r )
        ^ ( one @ Value { Tab r } )
    } {}
    : i level \ ( arg_int vm co b n + sh 1 )
    : i f ( __at_level tc level == sh 1 )
    ? == f -1 { ^ ( one @ Value { Nil } ) } {}
    ? == f -2 {
        : Value self ( mem_dup ( slot co - b 1 ) )
        ( __info vm tc self ( co_get tc CO_DEPTH ) what r )
        ^ ( one @ Value { Tab r } )
    } {}
    : Value fv ( __frame_function tc f )
    ( __info vm tc fv f what r )
    ^ ( one @ Value { Tab r } )
}

// ── Locals ──────────────────────────────────────────────────────────

: Local { i at String name }

// Local n of frame f: its slot and name, slot -1 when there is none.
@ __local Coroutine co i f i n → Local {
    : Local nothing @ Local { -1 ( string_new ) }
    : i base ( frame_get co f F_BASE )
    ? != K_LUA ( frame_get co f F_KIND ) {
        : i end ? < + f 1 ( co_get co CO_DEPTH ) ( frame_get co + f 1 F_SLOT ) ( co_get co CO_TOP )
        ? & & == K_NATIVE ( frame_get co f F_KIND ) > n 0 < + base n end {
            ^ @ Local { + base n ( string_from `(C temporary)` ) }
        } {}
        ^ nothing
    } {}
    : ( Rc Closure ) c ( frame_closure co f )
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
    ? < n 0 {
        : i nv ( frame_get co f F_X )
        ? | ! . p vararg > - 0 n nv { ^ nothing } {}
        ^ @ Local { + - - base 1 nv - - 0 n 1 ( string_from `(vararg)` ) }
    } {}
    : i pc - ( frame_get co f F_PC ) 1
    : ~ i left n
    ~ x . p locs {
        ? & <= . x from pc > . x to pc {
            = left - left 1
            ? == left 0 { ^ @ Local { + base . x reg ( string_clone . x name ) } } {}
        } {}
    }
    // A register in use for something else: below the next call's.
    : i limit ? < + f 1 ( co_get co CO_DEPTH ) ( frame_get co + f 1 F_SLOT ) ( co_get co CO_TOP )
    ? & > n 0 <= n - limit base { ^ @ Local { - + base n 1 ( string_from `(temporary)` ) } } {}
    ^ nothing
}

@ __read_slot Coroutine co i at → Value {
    ?? ( slot co at ) {
        Ref r → {
            : Value v ( rc_get [Value] r )
            ^ ( mem_dup v )
        }
        _ → { ^ ( mem_dup ( slot co at ) ) }
    }
}

@ __write_slot Coroutine co i at Value v → v {
    ?? ( slot co at ) {
        Ref r → { ( rc_set [Value] r ( mem_dup v ) ) }
        _ → { ( vec_put [Value] . co st at ( mem_dup v ) ) }
    }
}

@ __getlocal inout Vm vm Coroutine co i b i n → !Ret Value {
    : Target g ( __target vm co b n )
    : i sh . g shift
    : Coroutine tc ( rc_get [Coroutine] . g t )
    : i which \ ( arg_int vm co b n + sh 2 )
    ?? ( arg co b n + sh 1 ) {
        Fun c → {
            // A parameter's name.
            : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
            ? | < which 1 > which . p nparams { ^ ( one @ Value { Nil } ) } {}
            ? >= - which 1 ( vec_len [LocVar] . p locs ) { ^ ( one @ Value { Nil } ) } {}
            ^ ( str_ret ( string_clone . ( vec_at [LocVar] . p locs - which 1 ) name ) )
        }
        Nat _c → { ^ ( one @ Value { Nil } ) }
        NatC _c → { ^ ( one @ Value { Nil } ) }
        _ → {}
    }
    : i level \ ( arg_int vm co b n + sh 1 )
    : i f ( __at_level tc level == sh 1 )
    ? == f -1 { ^ ( arg_error [Ret] vm co + sh 1 `level out of range` ) } {}
    ? == f -2 {
        ? & >= which 1 <= which n {
            ( push_ret vm ( str_lit `(C temporary)` ) )
            ( push_ret vm ( mem_dup ( arg co b n which ) ) )
            ^ ( many )
        } {}
        ^ ( one @ Value { Nil } )
    } {}
    : Local x ( __local tc f which )
    ? < . x at 0 { ^ ( one @ Value { Nil } ) } {}
    ( push_ret vm ( str_of ( string_clone . x name ) ) )
    ( push_ret vm ( __read_slot tc . x at ) )
    ^ ( many )
}

@ __setlocal inout Vm vm Coroutine co i b i n → !Ret Value {
    : Target g ( __target vm co b n )
    : i sh . g shift
    : Coroutine tc ( rc_get [Coroutine] . g t )
    : i level \ ( arg_int vm co b n + sh 1 )
    : i which \ ( arg_int vm co b n + sh 2 )
    : i f ( __at_level tc level == sh 1 )
    ? < f 0 { ^ ( arg_error [Ret] vm co + sh 1 `level out of range` ) } {}
    : Local x ( __local tc f which )
    ? < . x at 0 { ^ ( one @ Value { Nil } ) } {}
    : Value v ( mem_dup ( arg co b n + sh 3 ) )
    ( __write_slot tc . x at v )
    ^ ( str_ret ( string_clone . x name ) )
}

// ── Upvalues ────────────────────────────────────────────────────────

@ __upvalue_name Proto p i k → String {
    : String n ( string_clone . ( vec_at [UpDesc] . p ups k ) name )
    ^ ? == 0 ( string_len n ) ( string_from `(no name)` ) n
}

@ __getupvalue inout Vm vm Coroutine co i b i n b set → !Ret Value {
    : i k \ ( arg_int vm co b n 2 )
    : Value f \ ( arg_fun vm co b n 1 )
    ? set { \ ( need_any vm co b n 3 ) } {}
    ?? f {
        Fun c → {
            : Closure cl ( rc_get [Closure] c )
            ? | < k 1 > k ( vec_len [( Rc Value )] . cl ups ) { ^ ( none ) } {}
            : Proto p ( rc_get [Proto] . cl proto )
            : ( Rc Value ) box ( rc_clone [Value] ( vec_at [( Rc Value )] . cl ups - k 1 ) )
            ( push_ret vm ( str_of ( __upvalue_name p - k 1 ) ) )
            ? set { ( rc_set [Value] box ( mem_dup ( arg co b n 3 ) ) ) } {
                ( push_ret vm ( mem_dup ( rc_get [Value] box ) ) )
            }
            ^ ( many )
        }
        NatC c → {
            : ( Vec Value ) ups . ( rc_get [NatClosure] c ) ups
            ? | < k 1 > k ( vec_len [Value] ups ) { ^ ( none ) } {}
            ( push_ret vm ( str_lit `` ) )
            ? ! set { ( push_ret vm ( mem_dup ( vec_at [Value] ups - k 1 ) ) ) } {}
            ^ ( many )
        }
        _ → { ^ ( none ) }
    }
}

// The upvalue's box, for upvalueid and upvaluejoin.
@ __box_of Vm vm Coroutine co i b i n i at → !?( Rc Value ) Value {
    : i k \ ( arg_int vm co b n + at 1 )
    : Value f \ ( arg_fun vm co b n at )
    ?? f {
        Fun c → {
            : Closure cl ( rc_get [Closure] c )
            ? & >= k 1 <= k ( vec_len [( Rc Value )] . cl ups ) {
                ^ @ !?( Rc Value ) Value { T @ ?( Rc Value ) { T ( rc_clone [Value] ( vec_at [( Rc Value )] . cl ups - k 1 ) ) } }
            } {}
        }
        _ → {}
    }
    ^ @ !?( Rc Value ) Value { T @ ?( Rc Value ) { F } }
}

// ── The library ─────────────────────────────────────────────────────

@ debug_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        DbgTraceback → {
            : Target g ( __target vm co b n )
            : i sh . g shift
            : Value m ( mem_dup ( arg co b n + sh 1 ) )
            : String o ( string_new )
            ?? m {
                Str x → { ( string_append o . ( rc_get [LStr] x ) text ) ( string_push_char o 10 ) }
                Int _x → { ( string_append o ( to_text m ) ) ( string_push_char o 10 ) }
                Num _x → { ( string_append o ( to_text m ) ) ( string_push_char o 10 ) }
                Nil → {}
                _ → { ^ ( one m ) }
            }
            : i level \ ( opt_int vm co b n + sh 2 ? == sh 1 0 1 )
            : Coroutine tc ( rc_get [Coroutine] . g t )
            : ~ i skip ? == sh 1 level - level 1
            ? < skip 0 {
                ( string_push_str o `stack traceback:\n\t[C]: in function 'debug.traceback'` )
                : String rest ( string_new )
                ( traceback vm tc 0 rest )
                ( string_push_window o ( string_bytes rest ) 16 - ( string_len rest ) 16 )
                ^ ( str_ret o )
            } {}
            ( traceback vm tc skip o )
            ^ ( str_ret o )
        }
        DbgGetinfo → { ^ ( __getinfo vm co b n ) }
        DbgGetlocal → { ^ ( __getlocal vm co b n ) }
        DbgSetlocal → { ^ ( __setlocal vm co b n ) }
        DbgGetupvalue → { ^ ( __getupvalue vm co b n F ) }
        DbgSetupvalue → { ^ ( __getupvalue vm co b n T ) }
        DbgUpvalueid → {
            ?? ( arg co b n 1 ) {
                NatC c → {
                    : i k \ ( arg_int vm co b n 2 )
                    ? | < k 1 > k ( vec_len [Value] . ( rc_get [NatClosure] c ) ups ) { ^ ( one @ Value { Nil } ) } {}
                    ^ ( one @ Value { Light + # i c k } )
                }
                _ → {}
            }
            ?? \ ( __box_of vm co b n 1 ) {
                T x → { ^ ( one @ Value { Light # i x } ) }
                F → { ^ ( one @ Value { Nil } ) }
            }
        }
        DbgUpvaluejoin → {
            ?? \ ( __box_of vm co b n 1 ) { T _x → {} F → { ^ ( arg_error [Ret] vm co 2 `invalid upvalue index` ) } }
            ?? \ ( __box_of vm co b n 3 ) {
                F → { ^ ( arg_error [Ret] vm co 4 `invalid upvalue index` ) }
                T x → {
                    ?? ( arg co b n 1 ) {
                        Fun c → { ( vec_put [( Rc Value )] . ( rc_get [Closure] c ) ups - \ ( arg_int vm co b n 2 ) 1 x ) }
                        _ → {}
                    }
                    ^ ( none )
                }
            }
        }
        DbgGetmetatable → {
            : Value v ( arg co b n 1 )
            ?? ( meta_of vm v ) {
                T m → { ^ ( one @ Value { Tab ( rc_clone [Table] m ) } ) }
                F → { ^ ( one @ Value { Nil } ) }
            }
        }
        DbgSetmetatable → {
            : Value v ( mem_dup ( arg co b n 1 ) )
            : ~ ? ( Rc Table ) m @ ?( Rc Table ) { F }
            ?? ( arg co b n 2 ) {
                Tab t → { = m @ ?( Rc Table ) { T ( rc_clone [Table] t ) } }
                Nil → {}
                _ → { ^ ( arg_type_error [Ret] vm co b n 2 `nil or table` ) }
            }
            ?? v {
                Tab t → { ( tab_set_meta t m ) }
                _ → { ( vec_put [? ( Rc Table )] . vm metas ( type_index v ) m ) }
            }
            ^ ( one v )
        }
        DbgGetregistry → { ^ ( one @ Value { Tab ( rc_clone [Table] . vm registry ) } ) }
        DbgGetuservalue → {
            ( push_ret vm @ Value { Nil } )
            ( push_ret vm @ Value { Bool F } )
            ^ ( many )
        }
        DbgSetuservalue → {
            ?? ( arg co b n 1 ) { Light _x → { ^ ( arg_error [Ret] vm co 1 `userdata expected, got light userdata` ) } FileV _x → { ^ ( one @ Value { Nil } ) } _ → {} }
            ^ ( arg_type_error [Ret] vm co b n 1 `userdata` )
        }
        DbgSethook → { ^ ( __sethook vm co b n ) }
        DbgGethook → {
            : Target g ( __target vm co b n )
            : Coroutine tc ( rc_get [Coroutine] . g t )
            : i mask ( vec_at [i] . tc hook HK_MASK )
            ? == 0 ( co_get tc CO_HOOKED ) { ^ ( one @ Value { Nil } ) } {}
            : String m ( string_new )
            ? != 0 & mask HM_CALL { ( string_push_char m 99 ) } {}
            ? != 0 & mask HM_RETURN { ( string_push_char m 114 ) } {}
            ? != 0 & mask HM_LINE { ( string_push_char m 108 ) } {}
            ( push_ret vm ( mem_dup ( vec_at [Value] . tc hookf 0 ) ) )
            ( push_ret vm ( str_of m ) )
            ( push_ret vm @ Value { Int ( vec_at [i] . tc hook HK_COUNT ) } )
            ^ ( many )
        }
        DbgDebug → { ^ ( __debug_loop vm co ) }
        LuaMessage → { ^ ( __message vm co b n ) }
        _ → { ^ ( none ) }
    }
}

// Commands from the standard input, until `cont`.
@ __debug_loop inout Vm vm Coroutine co → !Ret Value {
    ~ T {
        ( nurl_eprint `lua_debug> ` )
        ?? ( stdin_line vm ) {
            F → { ^ ( none ) }
            T t → {
                ? != 0 ( nurl_str_eq ( string_data t ) `cont` ) { ^ ( none ) } {}
                : ~ Value e @ Value { Nil }
                : Value env ( globals_value vm )
                ?? ( compile vm t ( string_from `=(debug command)` ) env ) {
                    F m → { = e ( str_of m ) }
                    T f → { ?? ( try_value vm co f ( vec_new [Value] ) 0 ) { T _x → {} F x → { = e x } } }
                }
                ? ! ( is_nil e ) {
                    : String m \ ( tostring vm co e )
                    ( nurl_eprintln ( string_data m ) )
                } {}
            }
        }
    }
    ^ ( none )
}

// An error as the text that the program ends with: a value that is not a
// string says what it is, unless it can say so itself.
@ __message inout Vm vm Coroutine co i b i n → !Ret Value {
    : Value e ( mem_dup ( arg co b n 1 ) )
    : ~ String o ( string_new )
    ?? e {
        Str x → { ( string_append o . ( rc_get [LStr] x ) text ) }
        Int _x → { = o ( to_text e ) }
        Num _x → { = o ( to_text e ) }
        _ → {
            ? ! ( is_nil ( metamethod vm e EV_TOSTRING ) ) { ^ ( str_ret \ ( tostring vm co e ) ) } {}
            ( string_push_str o `(error object is a ` )
            ( string_push_str o ( type_name e ) )
            ( string_push_str o ` value)` )
        }
    }
    ( string_push_char o 10 )
    ( traceback vm co 0 o )
    ^ ( str_ret o )
}

@ copy_hook Coroutine to Coroutine from → v {
    : ~ i k 0
    ~ < k HK_FIELDS { ( vec_put [i] . to hook k ( vec_at [i] . from hook k ) ) = k + k 1 }
    ( vec_put [i] . to hook HK_BUSY 0 )
    ( vec_clear [Value] . to hookf )
    ( vec_push [Value] . to hookf ( mem_dup ( vec_at [Value] . from hookf 0 ) ) )
    ( co_put to CO_HOOKED 1 )
}

@ __sethook inout Vm vm Coroutine co i b i n → !Ret Value {
    : Target g ( __target vm co b n )
    : i sh . g shift
    : Coroutine tc ( rc_get [Coroutine] . g t )
    ? ( is_nil ( arg co b n + sh 1 ) ) {
        ( co_put tc CO_HOOKED 0 )
        ( vec_put [i] . tc hook HK_MASK 0 )
        ( vec_clear [Value] . tc hookf )
        ^ ( none )
    } {}
    : Value f \ ( arg_fun vm co b n + sh 1 )
    : ( Rc LStr ) x \ ( arg_str vm co b n + sh 2 )
    : i count \ ( opt_int vm co b n + sh 3 0 )
    : String m . ( rc_get [LStr] x ) text
    : ~ i mask 0
    ? ( string_contains m `c` ) { = mask | mask HM_CALL } {}
    ? ( string_contains m `r` ) { = mask | mask HM_RETURN } {}
    ? ( string_contains m `l` ) { = mask | mask HM_LINE } {}
    ? > count 0 { = mask | mask HM_COUNT } {}
    : ( Vec i ) hk . tc hook
    ( vec_put [i] hk HK_COUNT count )
    ( vec_put [i] hk HK_LEFT count )
    ( vec_put [i] hk HK_MASK mask )
    ( vec_put [i] hk HK_LINE -1 )
    ( vec_clear [Value] . tc hookf )
    ( vec_push [Value] . tc hookf f )
    ( co_put tc CO_HOOKED ? == mask 0 0 1 )
    ^ ( none )
}
