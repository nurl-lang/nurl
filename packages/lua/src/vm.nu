// vm.nu — the interpreter: frames, calls, errors and the instruction
// loop.
//
// A call of a Lua function, a metamethod, `pcall` and the closing of a
// variable are frames on the coroutine's own stack, never on the native
// one, so a coroutine may yield inside any of them. Only a library
// function that calls back (`table.sort`, `string.gsub`) runs a loop
// inside the loop; there a yield is an error, as in the reference
// implementation.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/signal.nu`
$ `value.nu`
$ `code.nu`
$ `arith.nu`
$ `natives.nu`
$ `file.nu`

// ── State ───────────────────────────────────────────────────────────

: Vm {
    ( Rc Table ) globals
    ( Rc Table ) loaded
    ( Rc Table ) registry
    // The names of the metamethods, numbered as EV_*.
    ( Vec ( Rc LStr ) ) names
    // The metatables that types other than tables share: string, file,
    // and by `debug.setmetatable` the others (T_*).
    ( Vec ? ( Rc Table ) ) metas
    // A library function's results when they are not one.
    ( Vec Value ) rets
    // The coroutines that run: the current one is last.
    ( Vec ( Rc Coroutine ) ) running
    // Loops inside loops.
    i depth
    // The error on its way, and whether its message handler has run.
    Value err
    b handled
    // Message handlers that run.
    i handling
    // When the state was made, for `os.clock`.
    i born
    // The random generator's state.
    ( Vec i ) seed
    ( Vec i ) opts
    ( Vec ( Rc OpenFile ) ) files
    // The Lua values of the open files, by the same numbers: a file whose
    // value is gone is closed.
    ( Vec ( Weak LuaFile ) ) handles
    // io.input and io.output.
    Value input
    Value output
    // The objects with a `__gc`, in the order they got it.
    ( Vec ( Rc Table ) ) finalize
}

: i HK_MASK 0
: i HK_COUNT 1
: i HK_LEFT 2
: i HK_LINE 3  // the line of the last instruction seen
: i HK_BUSY 4  // the hook function runs
: i HK_FTRANSFER 5
: i HK_NTRANSFER 6
: i HK_PC 7
: i HK_FIELDS 8

: i HM_CALL 1
: i HM_RETURN 2
: i HM_LINE 4
: i HM_COUNT 8

: i MAX_NATIVE 195
: i MAX_STACK 1000000

// Vm.opts
: i VO_WARN 0
: i VO_GENERATIONAL 1
: i VO_STOPPED 2
: i VO_GC 3  // there are weak tables or finalizers
: i VO_MADE 4  // objects made since the last round
: i VO_LIVE 5  // objects that the last round reached
: i VO_COLLECTING 6
: i VO_DUE 7  // steps left in a round that `step` began
: i VO_CLOSING 8  // the state is being closed
: i VO_INTERRUPT 9  // the signal that interrupts what runs, 0 for none; -1: it has come
: i VO_CATCH 10  // … and that is to interrupt each `lua_call`
: i VO_FIELDS 11

: i T_NIL 0
: i T_BOOL 1
: i T_NUM 2
: i T_STR 3
: i T_FUN 4
: i T_CO 5
: i T_FILE 6
: i T_LIGHT 7

: i EV_INDEX 14
: i EV_NEWINDEX 15
: i EV_CALL 16
: i EV_CONCAT 17
: i EV_LEN 18
: i EV_EQ 19
: i EV_LT 20
: i EV_LE 21
: i EV_CLOSE 22
: i EV_GC 23
: i EV_MODE 24
: i EV_NAME 25
: i EV_TOSTRING 26
: i EV_PAIRS 27
: i EV_METATABLE 28

// Coroutine.reg
: i CO_DEPTH 0  // frames on the stack
: i CO_STATUS 1
: i CO_TOP 2  // the first stack slot free for a call to use
: i CO_OPEN 3  // the end of the values an open call or `...` gave
: i CO_NNY 4  // library functions under way that call back
: i CO_AT 5  // yielded: the slot its results go to, and how many
: i CO_WANT 6
: i CO_FROM 7  // yielded values: first slot, number
: i CO_COUNT 8
: i CO_FN 9  // the slot of the library function that runs
: i CO_HOOKED 10  // 1: there is a hook
: i CO_REGS 11

: i ST_SUSPENDED 0
: i ST_RUNNING 1
: i ST_NORMAL 2
: i ST_DEAD 3

// A frame is FRAME numbers of Coroutine.fr.
: i FRAME 8
: i F_KIND 0
: i F_BASE 1  // the first register; other kinds: the called slot
: i F_PC 2
: i F_WANT 3  // results wanted, < 0 all
: i F_SLOT 4  // where the results go
: i F_X 5
: i F_Y 6
: i F_Z 7

// The kinds: a Lua function, or what to do with the results of the call
// above it.
: i K_LUA 0
: i K_STORE 1  // into slot x
: i K_JUMP 2  // jump to y when their truth is x
: i K_VOID 3
: i K_PCALL 4  // status and results to slot x, y wanted; z: handler's slot
: i K_CONCAT 5  // into slot y, then concatenate x … y into z
: i K_ERRCLOSE 6  // close the next variable of a failed call
: i K_NATIVE 7  // a library function that calls back; base: its slot
: i IN_HOOK 2  // F_Z of a Lua function that a hook called; 1: by a tail call
: i IN_GC 3  // … that is a finalizer
: i K_COUNTED 8  // z results came: to slot x, y wanted

: Ret { i n Value v }

// Ret.n for results in Vm.rets.
: i RET_MANY -1

// What a call came to, for the loop: go on, run the new top frame, an
// error in Vm.err, a yield.
: i GO_ON 0
: i NEW_FRAME 1
: i FAILED 2
: i YIELDED 3

@ one sink Value v → !Ret Value { ^ @ !Ret Value { T @ Ret { 1 v } } }

@ none → !Ret Value { ^ @ !Ret Value { T @ Ret { 0 @ Value { Nil } } } }

@ many → !Ret Value { ^ @ !Ret Value { T @ Ret { RET_MANY @ Value { Nil } } } }

@ co_new → ( Rc Coroutine ) {
    ^ ( rc_new [Coroutine] @ Coroutine {
        ( vec_new [Value] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_zeroed [i] CO_REGS ) ( vec_new [Value] )
        ( vec_zeroed [i] HK_FIELDS ) ( vec_new [Value] )
    } )
}

@ co_get Coroutine co i r → i { ^ ( vec_at [i] . co reg r ) }

@ co_put Coroutine co i r i x → v { ( vec_put [i] . co reg r x ) }

// The error a coroutine died of.
@ co_error Coroutine co → Value {
    ? == 0 ( vec_len [Value] . co died ) { ^ @ Value { Nil } } {}
    ^ ( vec_at [Value] . co died 0 )
}

@ set_co_error Coroutine co sink Value e → v {
    ( vec_clear [Value] . co died )
    ( vec_push [Value] . co died e )
}

@ frame_get Coroutine co i f i field → i { ^ ( vec_at [i] . co fr + * f FRAME field ) }

@ frame_put Coroutine co i f i field i x → v { ( vec_put [i] . co fr + * f FRAME field x ) }

@ __push_frame Coroutine co i kind i base i want i slot i x i y i z → v {
    : i d ( co_get co CO_DEPTH )
    : i at * d FRAME
    ? >= at ( vec_len [i] . co fr ) {
        : ~ i k 0
        ~ < k FRAME { ( vec_push [i] . co fr 0 ) = k + k 1 }
    } {}
    ( vec_put [i] . co fr + at F_KIND kind )
    ( vec_put [i] . co fr + at F_BASE base )
    ( vec_put [i] . co fr + at F_PC 0 )
    ( vec_put [i] . co fr + at F_WANT want )
    ( vec_put [i] . co fr + at F_SLOT slot )
    ( vec_put [i] . co fr + at F_X x )
    ( vec_put [i] . co fr + at F_Y y )
    ( vec_put [i] . co fr + at F_Z z )
    ( co_put co CO_DEPTH + d 1 )
}

@ __pop_frame Coroutine co → v { ( co_put co CO_DEPTH - ( co_get co CO_DEPTH ) 1 ) }

// Slots up to `n` exist.
@ room Coroutine co i n → v {
    : i len ( vec_len [Value] . co st )
    ? < n len { ^ } {}
    : ~ i want * 2 len
    ? < want + n 16 { = want + n 16 } {}
    ( vec_reserve [Value] . co st - want len )
    ~ < ( vec_len [Value] . co st ) want { ( vec_push [Value] . co st @ Value { Nil } ) }
}

@ slot Coroutine co i k → Value { ^ ( vec_at [Value] . co st k ) }

@ __move Coroutine co i dst i src → v {
    ? != dst src { ( vec_put [Value] . co st dst ( vec_at [Value] . co st src ) ) } {}
}

@ __nil_out Coroutine co i from i to → v {
    : ~ i k from
    ~ < k to { ( vec_put [Value] . co st k @ Value { Nil } ) = k + k 1 }
}

// ── Metatables ──────────────────────────────────────────────────────

@ type_index Value v → i {
    ^ ?? v {
        Nil → T_NIL
        Bool _x → T_BOOL
        Int _x → T_NUM
        Num _x → T_NUM
        Str _x → T_STR
        Co _x → T_CO
        Light _x → T_LIGHT
        FileV _x → T_FILE
        _ → T_FUN
    }
}

@ meta_of Vm vm Value v → ?( Rc Table ) {
    ?? v {
        Tab t → { ^ . ( rc_get [Table] t ) meta }
        _ → { ^ ( vec_at [? ( Rc Table )] . vm metas ( type_index v ) ) }
    }
}

// The metamethod of a value for an event, nil when it has none.
@ metamethod Vm vm Value v i ev → Value {
    ?? ( meta_of vm v ) {
        T m → { ^ ( table_mm vm m ev ) }
        F → { ^ @ Value { Nil } }
    }
}

// A copy of it. (AGORA-1485: `( mem_dup ( metamethod … ) )` leaks what
// `metamethod` made itself, so the copy is taken of a name.)
@ find_mm Vm vm Value v i ev → Value {
    : Value m ( metamethod vm v ev )
    ^ ( mem_dup m )
}

@ find_table_mm Vm vm ( Rc Table ) t i ev → Value {
    : Value m ( table_mm vm t ev )
    ^ ( mem_dup m )
}

@ table_mm Vm vm ( Rc Table ) m i ev → Value {
    // (AGORA-1577: with the `rc_get` written in the call, what the table
    // lends is handed back as the caller's own, and freed twice.)
    : Table tb ( rc_get [Table] m )
    ^ ( tab_get_str tb ( vec_at [( Rc LStr )] . vm names ev ) )
}

// ── Errors ──────────────────────────────────────────────────────────

@ __lua_frame Coroutine co i f → b { ^ == K_LUA ( frame_get co f F_KIND ) }

@ frame_closure Coroutine co i f → ( Rc Closure ) {
    ?? ( slot co - ( frame_get co f F_BASE ) 1 ) {
        Fun c → { ^ ( rc_clone [Closure] c ) }
        _ → { ( nurl_panic `lua: a frame without its function` ) }
    }
    ^ ( rc_clone [Closure] ( frame_closure co - f 1 ) )
}

@ frame_line Coroutine co i f → i {
    : ( Rc Closure ) c ( frame_closure co f )
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
    : i pc - ( frame_get co f F_PC ) 1
    // (A function without line information is on line -1.)
    ? >= pc ( vec_len [i] . p lines ) { ^ -1 } {}
    ? < pc 0 { ^ . p line } {}
    ^ ( vec_at [i] . p lines pc )
}

// The frame of the function at a level: 1 is the one that runs, or that
// called the running library function. -1 past the last.
@ level_frame Coroutine co i level → i {
    : ~ i left level
    : ~ i k ( co_get co CO_DEPTH )
    ~ > k 0 {
        = k - k 1
        : i kind ( frame_get co k F_KIND )
        ? | == kind K_LUA | == kind K_PCALL == kind K_NATIVE {
            = left - left 1
            ? == left 0 { ^ k } {}
        } {}
    }
    ^ -1
}

// `source:line:` of the function at a level.
@ where Coroutine co i level → String {
    : i f ( level_frame co level )
    ? | < f 0 ! ( __lua_frame co f ) { ^ ( string_new ) } {}
    : ( Rc Closure ) c ( frame_closure co f )
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
    : String o ( string_clone . ( rc_get [LStr] . p short ) text )
    ( string_push_char o 58 )
    ( string_push_int o ( frame_line co f ) )
    ( string_push_str o `: ` )
    ^ o
}

@ error_text Coroutine co s msg → Value {
    : String o ( where co 1 )
    ( string_push_str o msg )
    ^ ( str_of o )
}

@ fail [A] Coroutine co s msg → !A Value { ^ @ !A Value { F ( error_text co msg ) } }

@ fail_str [A] Coroutine co String msg → !A Value {
    : String o ( where co 1 )
    ( string_append o msg )
    ^ @ !A Value { F ( str_of o ) }
}

// How a value's type is called in messages: `__name`, when it has one.
@ type_text Vm vm Value v → String {
    ?? v {
        Tab _t → {
            ?? ( metamethod vm v EV_NAME ) {
                Str x → { ^ ( string_clone . ( rc_get [LStr] x ) text ) }
                _ → {}
            }
        }
        FileV _x → { ^ ( string_from `FILE*` ) }
        _ → {}
    }
    ^ ( string_from ( type_name v ) )
}

: VarName { s kind String name }

@ __no_name → VarName { ^ @ VarName { `` ( string_new ) } }

@ __local_name Proto p i reg i pc → ?String {
    ~ x . p locs {
        ? & == . x reg reg & <= . x from pc > . x to pc { ^ @ ?String { T ( string_clone . x name ) } } {}
    }
    ^ @ ?String { F }
}

// The last instruction before pc that sets a register, or -1.
@ __setter Proto p i reg i pc → i {
    : ~ i found -1
    : ~ i limit 0
    : ~ i k 0
    ~ < k pc {
        : Ins q ( vec_at [Ins] . p code k )
        : ~ b sets F
        ?? . q op {
            LoadNil → { = sets & >= reg . q a < reg + . q a . q b }
            TForCall → { = sets >= reg + . q a 4 }
            Call | TailCall → { = sets >= reg . q a }
            SelfOp → { = sets | == reg . q a == reg + . q a 1 }
            Vararg → { = sets >= reg . q a }
            Jmp → {
                // A jump forward over pc ends nothing; to before pc, what
                // it skipped may not have run.
                ? & <= . q d pc > . q d limit { = limit . q d } {}
            }
            TestSet | Test | Eq | Lt | Le | EqK | LtK | LeK | GtK | GeK → {
                ? & <= . q d pc > . q d limit { = limit . q d } {}
                = sets ?? . q op { TestSet → == reg . q a _ → F }
            }
            SetUp | SetTabUp | SetTab | SetField | SetInt | SetRef | SetList | Return | Return0 | Return1 | Tbc | Close | MkRef | ForPrep | ForLoop | TForLoop → {}
            _ → { = sets == reg . q a }
        }
        ? sets { = found ? < k limit -1 k } {}
        = k + k 1
    }
    ^ found
}

@ __const_name Proto p i k → String {
    ?? ( vec_at [Value] . p ks k ) {
        Str x → { ^ ( string_clone . ( rc_get [LStr] x ) text ) }
        _ → { ^ ( string_from `?` ) }
    }
}

@ __up_name Proto p i u → String { ^ ( string_clone . ( vec_at [UpDesc] . p ups u ) name ) }

@ __is_env String n → b { ^ != 0 ( nurl_str_eq ( string_data n ) `_ENV` ) }

// Whether register `reg` holds a variable `_ENV`, so that a field of it is a
// global. (Not `reg_name`, which would look through all of `a.b.c.d` for it.)
@ __holds_env Proto p i reg i pc → b {
    : ~ i r reg
    : ~ i before pc
    ~ T {
        ?? ( __local_name p r before ) { T n → { ^ ( __is_env n ) } F → {} }
        : i at ( __setter p r before )
        ? < at 0 { ^ F } {}
        : Ins q ( vec_at [Ins] . p code at )
        ?? . q op {
            Move → {
                ? >= . q b . q a { ^ F } {}
                = r . q b
                = before at
            }
            GetRef → { ^ ?? ( __local_name p . q b at ) { T n → ( __is_env n ) F → F } }
            GetUp → { ^ ( __is_env ( __up_name p . q b ) ) }
            _ → { ^ F }
        }
    }
    ^ F
}

@ reg_name Proto p i reg i pc → VarName {
    ?? ( __local_name p reg pc ) { T n → { ^ @ VarName { `local` n } } F → {} }
    : i at ( __setter p reg pc )
    ? < at 0 { ^ ( __no_name ) } {}
    : Ins q ( vec_at [Ins] . p code at )
    ?? . q op {
        Move → { ? < . q b . q a { ^ ( reg_name p . q b at ) } {} }
        GetRef → { ?? ( __local_name p . q b at ) { T n → { ^ @ VarName { `local` n } } F → {} } }
        GetTabUp → {
            : String t ( __up_name p . q b )
            ^ @ VarName { ? ( __is_env t ) `global` `field` ( __const_name p . q c ) }
        }
        GetField → {
            ^ @ VarName { ? ( __holds_env p . q b at ) `global` `field` ( __const_name p . q c ) }
        }
        GetTab → {
            : i ks ( __setter p . q c at )
            ? >= ks 0 {
                : Ins kq ( vec_at [Ins] . p code ks )
                ?? . kq op { LoadK → { ^ @ VarName { `field` ( __const_name p . kq b ) } } _ → {} }
            } {}
            ^ @ VarName { `field` ( string_from `?` ) }
        }
        GetInt → { ^ @ VarName { `field` ( string_from `?` ) } }
        GetUp → { ^ @ VarName { `upvalue` ( __up_name p . q b ) } }
        LoadK → {
            ?? ( vec_at [Value] . p ks . q b ) {
                Str _x → { ^ @ VarName { `constant` ( __const_name p . q b ) } }
                _ → {}
            }
        }
        SelfOp → { ? == reg . q a { ^ @ VarName { `method` ( __const_name p . q c ) } } {} }
        _ → {}
    }
    ^ ( __no_name )
}

@ described VarName n → String {
    : String o ( string_new )
    ? == 0 ( nurl_str_len . n kind ) { ^ o } {}
    ( string_push_str o ` (` )
    ( string_push_str o . n kind )
    ( string_push_str o ` '` )
    ( string_append o . n name )
    ( string_push_str o `')` )
    ^ o
}

// What the running function calls the value in a stack slot, as
// ` (local 'x')`; empty when it has no name.
@ slot_info Coroutine co i at → String {
    : i f - ( co_get co CO_DEPTH ) 1
    ? | < f 0 ! ( __lua_frame co f ) { ^ ( string_new ) } {}
    : ( Rc Closure ) c ( frame_closure co f )
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
    : i reg - at ( frame_get co f F_BASE )
    ? | < reg 0 >= reg . p nregs { ^ ( string_new ) } {}
    ^ ( described ( reg_name p reg - ( frame_get co f F_PC ) 1 ) )
}

// `attempt to <what> a <type> value (<name>)`; at < 0: no name.
@ type_error [A] Vm vm Coroutine co s what Value v i at → !A Value {
    : String m ( string_from `attempt to ` )
    ( string_push_str m what )
    ( string_push_str m ` a ` )
    ( string_append m ( type_text vm v ) )
    ( string_push_str m ` value` )
    ? >= at 0 { ( string_append m ( slot_info co at ) ) } {}
    ^ ( fail_str [A] co m )
}

// ── Calls ───────────────────────────────────────────────────────────

// Set up a call of the value in slot f with n arguments after it. A Lua
// function becomes the new top frame; a library function runs, and its
// results are in slot f and on. `kind` other than K_LUA is a frame that
// takes the results.
@ call_at inout Vm vm Coroutine co i f i n0 i want i kind i x i y i z → !i Value {
    ? != kind K_LUA { ( __push_frame co kind f want f x y z ) } {}
    : ~ i n n0
    : ~ i tries 0
    ~ T {
        ?? ( slot co f ) {
            Fun c → {
                : ( Rc Closure ) fc ( rc_clone [Closure] c )
                ^ ( __enter_lua vm co ( rc_get [Closure] fc ) f n want )
            }
            Nat fn → {
                ?? fn {
                    PCall → { ^ ( __call_protected vm co f n want kind F ) }
                    XPCall → { ^ ( __call_protected vm co f n want kind T ) }
                    CoYield → {
                        : i _h \ ( hook_event vm co HM_CALL `call` -1 )
                        ^ ( __yield vm co f n want )
                    }
                    Pairs → {
                        ? > n 0 {
                            : Value mm ( find_mm vm ( slot co + f 1 ) EV_PAIRS )
                            ? ! ( is_nil mm ) {
                                ( vec_put [Value] . co st f mm )
                                ^ ( __call_counted vm co f 1 3 want kind )
                            } {}
                        } {}
                    }
                    DoFile → { ^ ( __do_file vm co f n want kind ) }
                    _ → {}
                }
                ( co_put co CO_TOP + + f 1 n )
                ( co_put co CO_FN f )
                ? != 0 ( co_get co CO_HOOKED ) { ^ ( __hooked_native vm co fn f n want kind ) } {}
                : Ret r \ ( __native vm co fn f n )
                ( __deliver vm co r f want )
                ? != kind K_LUA { ^ ( __continue vm co ) } {}
                // (After `debug.sethook` the loop is to look again.)
                ? != 0 ( co_get co CO_HOOKED ) {
                    \ ( __native_event vm co f HM_RETURN `return` )
                    ^ @ !i Value { T NEW_FRAME }
                } {}
                ^ @ !i Value { T GO_ON }
            }
            NatC c → {
                ( co_put co CO_TOP + + f 1 n )
                ( co_put co CO_FN f )
                : ( Rc NatClosure ) nc ( rc_clone [NatClosure] c )
                : Ret r \ ( __native vm co . ( rc_get [NatClosure] nc ) fn f n )
                ( __deliver vm co r f want )
                ? != kind K_LUA { ^ ( __continue vm co ) } {}
                ^ @ !i Value { T GO_ON }
            }
            _ → {}
        }
        // Not a function: `__call` takes the value as its first argument.
        : Value v ( mem_dup ( slot co f ) )
        : Value mm ( find_mm vm v EV_CALL )
        ? | ( is_nil mm ) > tries 200 {
            ? | == kind K_LUA == kind K_PCALL {
                ? & == kind K_LUA & > ( co_get co CO_DEPTH ) 0 ( __at_iterator co ) {
                    : String m ( string_from `attempt to call a ` )
                    ( string_append m ( type_text vm v ) )
                    ( string_push_str m ` value (for iterator 'for iterator')` )
                    ^ ( fail_str [i] co m )
                } {}
                ^ ( type_error [i] vm co `call` v ? == kind K_LUA f -1 )
            } {}
            : VarName mn ( call_name co ( co_get co CO_DEPTH ) )
            ( __pop_frame co )
            : String m ( string_from `attempt to call a ` )
            ( string_append m ( type_text vm v ) )
            ( string_push_str m ` value` )
            ( string_append m ( described mn ) )
            ^ ( fail_str [i] co m )
        } {}
        ( room co + + f n 2 )
        : ~ i k + f n
        ~ >= k f { ( __move co + k 1 k ) = k - k 1 }
        ( vec_put [Value] . co st f mm )
        = n + n 1
        = tries + tries 1
    }
    ^ @ !i Value { T GO_ON }
}

// A call that gives `count` results, of which the caller takes `want`.
@ __call_counted inout Vm vm Coroutine co i f i n i count i want i kind → !i Value {
    ^ ( call_at vm co f n count K_COUNTED f want count )
}

// Call a library function. When it fails, it is the top level for the
// message handler and `debug`, as is a function it called back.
@ __native inout Vm vm Coroutine co Fn fn i f i n → !Ret Value {
    : i depth ( co_get co CO_DEPTH )
    ?? ( native vm co fn + f 1 n ) {
        T r → { ^ @ !Ret Value { T r } }
        F e → {
            ? == depth ( co_get co CO_DEPTH ) { ( __push_frame co K_NATIVE f 0 f 0 0 0 ) } {}
            // It may have given some results before it failed.
            ( vec_clear [Value] . vm rets )
            ^ @ !Ret Value { F e }
        }
    }
}

@ __do_file inout Vm vm Coroutine co i f i n i want i kind → !i Value {
    ( co_put co CO_TOP + + f 1 n )
    ( co_put co CO_FN f )
    ?? \ ( file_function vm co + f 1 n ) {
        T fv → {
            ( vec_put [Value] . co st f fv )
            ^ ( call_at vm co f 0 want K_LUA 0 0 0 )
        }
        F e → { ^ @ !i Value { F ( str_of e ) } }
    }
}

// An event of the library function in slot f, which has a level of its
// own meanwhile.
@ __native_event inout Vm vm Coroutine co i f i mask s name → !v Value {
    : i depth ( co_get co CO_DEPTH )
    ( __push_frame co K_NATIVE f 0 f 0 0 0 )
    : i _x \ ( hook_event vm co mask name -1 )
    ( co_put co CO_DEPTH depth )
    ^ @ !v Value { T 0 }
}

@ __hooked_native inout Vm vm Coroutine co Fn fn i f i n i want i kind → !i Value {
    ( hook_transfer co 1 n )
    \ ( __native_event vm co f HM_CALL `call` )
    ( co_put co CO_TOP + + f 1 n )
    ( co_put co CO_FN f )
    : Ret r \ ( __native vm co fn f n )
    // The results stand above the arguments while the hook looks.
    : i at + + f 1 n
    ( __deliver vm co r at -1 )
    : i m - ( co_get co CO_OPEN ) at
    ( co_put co CO_TOP + at m )
    ( hook_transfer co + n 1 m )
    \ ( __native_event vm co f HM_RETURN `return` )
    ( move_results co at m f want )
    ? != kind K_LUA { ^ ( __continue vm co ) } {}
    ^ @ !i Value { T NEW_FRAME }
}

@ __at_iterator Coroutine co → b {
    : i f - ( co_get co CO_DEPTH ) 1
    ? ! ( __lua_frame co f ) { ^ F } {}
    : ( Rc Closure ) c ( frame_closure co f )
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
    : i pc - ( frame_get co f F_PC ) 1
    ? < pc 0 { ^ F } {}
    ^ ?? . ( vec_at [Ins] . p code pc ) op { TForCall → T _ → F }
}

@ __enter_lua Vm vm Coroutine co Closure c i f i n i want → !i Value {
    : Proto p ( rc_get [Proto] . c proto )
    : i np . p nparams
    : ~ i base + f 1
    // (A message handler still gets room to run in.)
    ? > + + base n . p nregs ? > . vm handling 0 + MAX_STACK 5000 MAX_STACK {
        ? > . vm handling 0 { ^ @ !i Value { F ( str_lit `error in error handling` ) } } {}
        ^ ( fail [i] co `stack overflow` )
    } {}
    ? . p vararg {
        // The arguments stay below; the function and its parameters are
        // copied above them.
        : i nb + + f n 2
        ( room co + nb . p nregs )
        ( __move co - nb 1 f )
        : ~ i k 0
        ~ & < k np < k n {
            ( __move co + nb k + base k )
            ( vec_put [Value] . co st + base k @ Value { Nil } )
            = k + k 1
        }
        ( __nil_out co + nb k + nb np )
        ( __push_frame co K_LUA nb want f ? > n np - n np 0 0 0 )
        ( co_put co CO_TOP + nb . p nregs )
        ^ @ !i Value { T NEW_FRAME }
    } {}
    ( room co + base . p nregs )
    ? < n np { ( __nil_out co + base n + base np ) } {}
    ( __push_frame co K_LUA base want f 0 0 0 )
    ( co_put co CO_TOP + base . p nregs )
    ^ @ !i Value { T NEW_FRAME }
}

// A library function's results into slot f and on, `want` of them.
@ __deliver inout Vm vm Coroutine co sink Ret r i f i want → v {
    ? == . r n RET_MANY {
        : i n ( vec_len [Value] . vm rets )
        : i m ? < want 0 n want
        ( room co + f m )
        : ~ i k 0
        ~ & < k m < k n {
            ( vec_put [Value] . co st + f k ( vec_at [Value] . vm rets k ) )
            = k + k 1
        }
        ( __nil_out co + f k + f m )
        ( co_put co CO_OPEN + f m )
        ( vec_clear [Value] . vm rets )
        ^
    } {}
    : i n . r n
    ? == want 0 { ( co_put co CO_OPEN f ) ^ } {}
    ( vec_put [Value] . co st f . r v )
    ? < want 0 { ( co_put co CO_OPEN + f n ) ^ } {}
    ? > want 1 { ( room co + f want ) ( __nil_out co + f 1 + f want ) } {}
}

// m values from slot `from` on, into slot f and on, `want` of them.
@ move_results Coroutine co i from i m i f i want → v {
    : i w ? < want 0 m want
    ( room co + f w )
    : ~ i k 0
    ~ & < k w < k m { ( __move co + f k + from k ) = k + k 1 }
    ( __nil_out co + f k + f w )
    ( co_put co CO_OPEN + f w )
}

@ __call_protected inout Vm vm Coroutine co i f i n i want i kind b handler → !i Value {
    ? < n ? handler 2 1 {
        ( co_put co CO_TOP + + f 1 n )
        ^ ( arg_error [i] vm co ? handler 2 1 `value expected` )
    } {}
    ? handler {
        // xpcall f h …: the handler goes below the function.
        ( vec_swap [Value] . co st + f 1 + f 2 )
        ^ ( call_at vm co + f 2 - n 2 -1 K_PCALL f want + f 1 )
    } {}
    ^ ( call_at vm co + f 1 - n 1 -1 K_PCALL f want 0 )
}

@ __yield inout Vm vm Coroutine co i f i n i want → !i Value {
    ? > ( co_get co CO_NNY ) 0 {
        ^ ( fail [i] co ? == 1 ( vec_len [( Rc Coroutine )] . vm running ) `attempt to yield from outside a coroutine` `attempt to yield across a C-call boundary` )
    } {}
    ( co_put co CO_AT f )
    ( co_put co CO_WANT want )
    ( co_put co CO_FROM + f 1 )
    ( co_put co CO_COUNT n )
    ( co_put co CO_TOP + + f 1 n )
    // The call of `yield` is a level while the coroutine waits in it.
    ( __push_frame co K_NATIVE f 0 f 0 0 0 )
    ^ @ !i Value { T YIELDED }
}

// The top frame is not a Lua function, and the call above it has given
// its results: do what the frame says.
@ __continue inout Vm vm Coroutine co → !i Value {
    : i t - ( co_get co CO_DEPTH ) 1
    : i kind ( frame_get co t F_KIND )
    : i at ( frame_get co t F_BASE )
    : i x ( frame_get co t F_X )
    : i y ( frame_get co t F_Y )
    : i z ( frame_get co t F_Z )
    ( __pop_frame co )
    ? == kind K_STORE { ( __move co x at ) ^ @ !i Value { T GO_ON } } {}
    ? == kind K_JUMP {
        ? == x ? ( truthy ( slot co at ) ) 1 0 { ( frame_put co - t 1 F_PC y ) } {}
        ^ @ !i Value { T NEW_FRAME }
    } {}
    ? == kind K_PCALL {
        : i m - ( co_get co CO_OPEN ) at
        ( vec_put [Value] . co st - at 1 @ Value { Bool T } )
        ( move_results co - at 1 + m 1 x y )
        ^ ( __after vm co )
    } {}
    ? == kind K_COUNTED {
        ( move_results co at z x y )
        ^ ( __after vm co )
    } {}
    ? == kind K_CONCAT {
        ( __move co y at )
        ^ ( concat vm co x + - y x 1 z )
    } {}
    ? == kind K_ERRCLOSE { ^ ( __close_failed vm co ) } {}
    ^ @ !i Value { T GO_ON }
}

// Results have been delivered to a call whose frame is gone: when the
// frame now on top waits for them, it goes on.
@ __after inout Vm vm Coroutine co → !i Value {
    ^ @ !i Value { T NEW_FRAME }
}

// ── Failed calls ────────────────────────────────────────────────────

// The nearest protected call at or above frame `floor`, or -1.
@ __protector Coroutine co i floor → i {
    : ~ i k - ( co_get co CO_DEPTH ) 1
    ~ >= k floor {
        ? == K_PCALL ( frame_get co k F_KIND ) { ^ k } {}
        = k - k 1
    }
    ^ -1
}

// An error has come to the loop that runs the frames from `floor` on.
// T when a protected call among them takes it.
@ __catch inout Vm vm Coroutine co i floor → b {
    ? ! . vm handled {
        : i p ( __protector co 0 )
        ? >= p 0 {
            : i handler ( frame_get co p F_Z )
            ? > handler 0 {
                // (A handler that fails is asked again about its own error, but
                // not for ever.)
                ? & < . vm depth MAX_NATIVE < . vm handling 10 {
                    = . vm handling + . vm handling 1
                    : Value hv ( mem_dup ( slot co handler ) )
                    : ( Vec Value ) args ( vec_new [Value] )
                    ( vec_push [Value] args . vm err )
                    ( co_put co CO_TOP ( stack_end co ) )
                    // (Not from a level of its own: it is as if the code that failed
                    // had called it.)
                    ?? ( call_unframed vm co hv args 1 0 ) {
                        T at → { = . vm err ( mem_dup ( slot co at ) ) }
                        F e → { = . vm err e }
                    }
                    = . vm handling - . vm handling 1
                } { = . vm err ( str_lit `error in error handling` ) }
            } {}
        } {}
        = . vm handled T
    } {}
    : i p ( __protector co floor )
    ? < p 0 { ^ F } {}
    ( co_put co CO_DEPTH + p 1 )
    : i s ( frame_get co p F_BASE )
    ( vec_put [Value] . co st s . vm err )
    = . vm err @ Value { Nil }
    = . vm handled F
    ^ T
}

// The end of the registers of the frames, the top one's included.
@ stack_end Coroutine co → i {
    : ~ i k - ( co_get co CO_DEPTH ) 1
    : ~ i end ( co_get co CO_TOP )
    ~ >= k 0 {
        ? ( __lua_frame co k ) {
            : ( Rc Closure ) c ( frame_closure co k )
            : i e + ( frame_get co k F_BASE ) . ( rc_get [Proto] . ( rc_get [Closure] c ) proto ) nregs
            ^ ? > e end e end
        } {}
        = k - k 1
    }
    ^ end
}

// The protected call on top has failed, its error in its slot: close the
// variables of the calls that are gone, one at a time, then give its
// results.
@ __close_failed inout Vm vm Coroutine co → !i Value {
    : i p - ( co_get co CO_DEPTH ) 1
    : i s ( frame_get co p F_BASE )
    : i nt ( vec_len [i] . co tbc )
    ? & > nt 0 > ( vec_at [i] . co tbc - nt 1 ) s {
        : i t ( vec_at [i] . co tbc - nt 1 )
        ( vec_truncate [i] . co tbc - nt 1 )
        ^ ( __call_close vm co t + t 1 ( mem_dup ( slot co s ) ) K_ERRCLOSE )
    } {}
    : i x ( frame_get co p F_X )
    : i y ( frame_get co p F_Y )
    ( __pop_frame co )
    ( vec_put [Value] . co st - s 1 @ Value { Bool F } )
    ( move_results co - s 1 2 x y )
    ^ @ !i Value { T NEW_FRAME }
}

@ __deref Value v → Value {
    ?? v {
        Ref r → { ^ ( mem_dup ( rc_get [Value] r ) ) }
        _ → { ^ ( mem_dup v ) }
    }
}

// Call the `__close` of the variable in slot t, from slot `at` up.
@ __call_close inout Vm vm Coroutine co i t i at sink Value err i kind → !i Value {
    ( room co + at 3 )
    : Value v ( __deref ( slot co t ) )
    : Value mm ( find_mm vm v EV_CLOSE )
    // (A value that lost its metamethod: the call of it is the error.)
    ( vec_put [Value] . co st at ? ( is_nil mm ) ( mem_dup v ) mm )
    ( vec_put [Value] . co st + at 1 v )
    ( vec_put [Value] . co st + at 2 err )
    ^ ( call_at vm co at 2 0 kind 0 0 0 )
}

// Close the variable in slot t of a coroutine whose frames are gone.
@ close_one inout Vm vm Coroutine co i t sink Value err → !i Value {
    ^ ( through vm co 0 ( __call_close vm co t + t 1 err K_VOID ) )
}

// ── Calls from library functions ────────────────────────────────────

// Call a value from inside a library function. The slot of the first
// result; `want` of them, or up to CO_OPEN when it is negative.
@ call_value inout Vm vm Coroutine co Value f ( Vec Value ) args i want → !i Value {
    ? >= . vm depth MAX_NATIVE {
        ^ ( fail [i] co `C stack overflow` )
    } {}
    : i at ( co_get co CO_TOP )
    : i n ( vec_len [Value] args )
    ( room co + + at n 2 )
    ( vec_put [Value] . co st at ( mem_dup f ) )
    : ~ i k 0
    ~ < k n {
        ( vec_put [Value] . co st + + at 1 k ( vec_at [Value] args k ) )
        = k + k 1
    }
    ^ ( __call_top vm co at n want )
}

// The call of a library function whose callee and arguments are in the
// slots from `at` on.
@ __call_top inout Vm vm Coroutine co i at i n i want → !i Value {
    // The function that calls is a level of its own for `debug` and
    // `error`.
    : i fslot ( co_get co CO_FN )
    ( __push_frame co K_NATIVE fslot 0 fslot 0 0 0 )
    : i floor ( co_get co CO_DEPTH )
    = . vm depth + . vm depth 1
    ( co_put co CO_NNY + ( co_get co CO_NNY ) 1 )
    : !i Value r ( call_through vm co at n want floor )
    ( co_put co CO_NNY - ( co_get co CO_NNY ) 1 )
    = . vm depth - . vm depth 1
    ( co_put co CO_TOP at )
    ( co_put co CO_FN fslot )
    // The frames of an error stay for a message handler and `debug`: what
    // catches the error drops them.
    // (AGORA-1439: a `\` over the binding would release the error twice.)
    ?? r {
        T _x → { ( co_put co CO_DEPTH - floor 1 ) }
        F e → { ^ @ !i Value { F e } }
    }
    ^ @ !i Value { T at }
}

// Call a value where an error is the caller's to handle, not the
// program's: nothing is left of the call.
@ try_value inout Vm vm Coroutine co Value f ( Vec Value ) args i want → !i Value {
    : i depth ( co_get co CO_DEPTH )
    : i top ( co_get co CO_TOP )
    ?? ( call_value vm co f args want ) {
        T at → { ^ @ !i Value { T at } }
        F e → {
            ( co_put co CO_DEPTH depth )
            ( co_put co CO_TOP top )
            = . vm handled F
            ^ @ !i Value { F e }
        }
    }
}

@ call_through inout Vm vm Coroutine co i at i n i want i floor → !i Value {
    : i go ( __sig vm ( call_at vm co at n want K_LUA 0 0 0 ) )
    ? == go GO_ON { ^ @ !i Value { T 0 } } {}
    ^ ( run vm co floor go )
}

@ call1 inout Vm vm Coroutine co Value f Value a → !Value Value {
    ? >= . vm depth MAX_NATIVE { ^ ( fail [Value] co `C stack overflow` ) } {}
    : i at ( co_get co CO_TOP )
    ( room co + at 3 )
    ( vec_put [Value] . co st at ( mem_dup f ) )
    ( vec_put [Value] . co st + at 1 ( mem_dup a ) )
    : i _at \ ( __call_top vm co at 1 1 )
    ^ @ !Value Value { T ( mem_dup ( slot co at ) ) }
}

@ call2 inout Vm vm Coroutine co Value f Value a Value b2 → !Value Value {
    ? >= . vm depth MAX_NATIVE { ^ ( fail [Value] co `C stack overflow` ) } {}
    : i at ( co_get co CO_TOP )
    ( room co + at 4 )
    ( vec_put [Value] . co st at ( mem_dup f ) )
    ( vec_put [Value] . co st + at 1 ( mem_dup a ) )
    ( vec_put [Value] . co st + at 2 ( mem_dup b2 ) )
    : i _at \ ( __call_top vm co at 2 1 )
    ^ @ !Value Value { T ( mem_dup ( slot co at ) ) }
}

// ── Operations with metamethods ─────────────────────────────────────

// Call a metamethod from the running function; `kind` says what is done
// with its result.
@ __call_mm inout Vm vm Coroutine co Value f Value a Value b2 i want i kind i x i y i z → !i Value {
    : i at ( co_get co CO_TOP )
    ( room co + at 4 )
    ( vec_put [Value] . co st at ( mem_dup f ) )
    ( vec_put [Value] . co st + at 1 ( mem_dup a ) )
    ( vec_put [Value] . co st + at 2 ( mem_dup b2 ) )
    ^ ( call_at vm co at 2 want kind x y z )
}

@ is_function Value v → b { ^ ?? v { Fun _x → T Nat _x → T NatC _x → T _ → F } }

: i MAX_META 2000

// st[dst] = obj[key]; `at` is the slot of obj, for messages.
@ __index inout Vm vm Coroutine co Value obj0 Value key i dst i at → !i Value {
    : ~ Value obj ( mem_dup obj0 )
    : ~ i tries 0
    ~ < tries MAX_META {
        : ~ Value mm @ Value { Nil }
        ?? obj {
            Tab t → {
                : Table tb ( rc_get [Table] t )
                : Value v ( tab_get tb key )
                ? ! ( is_nil v ) {
                    ( vec_put [Value] . co st dst ( mem_dup v ) )
                    ^ @ !i Value { T GO_ON }
                } {}
                ?? . tb meta { T m → { = mm ( find_table_mm vm m EV_INDEX ) } F → {} }
                ? ( is_nil mm ) {
                    ( vec_put [Value] . co st dst @ Value { Nil } )
                    ^ @ !i Value { T GO_ON }
                } {}
            }
            _ → {
                = mm ( find_mm vm obj EV_INDEX )
                ? ( is_nil mm ) { ^ ( __index_error vm co obj key ? == tries 0 at -1 ) } {}
            }
        }
        ? ( is_function mm ) { ^ ( __call_mm vm co mm obj key 1 K_STORE dst 0 0 ) } {}
        = obj mm
        = tries + tries 1
    }
    ^ ( fail [i] co `'__index' chain too long; possibly a loop` )
}

// at: the slot of the indexed value, -1 for none, -2 - u for upvalue u.
@ __index_error Vm vm Coroutine co Value obj Value key i at → !i Value {
    ? <= at -2 {
        : i f - ( co_get co CO_DEPTH ) 1
        : ( Rc Closure ) c ( frame_closure co f )
        : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
        : String m ( string_from `attempt to index a ` )
        ( string_append m ( type_text vm obj ) )
        ( string_push_str m ` value (upvalue '` )
        ( string_append m ( __up_name p - -2 at ) )
        ( string_push_str m `')` )
        ^ ( fail_str [i] co m )
    } {}
    : String info ? >= at 0 ( slot_info co at ) ( string_new )
    : String m ( string_from `attempt to index a ` )
    ( string_append m ( type_text vm obj ) )
    ( string_push_str m ` value` )
    ? > ( string_len info ) 0 { ( string_append m info ) } {
        // No name for the table: name the key.
        ?? key {
            Str k → {
                ( string_push_str m ` (field '` )
                ( string_append m . ( rc_get [LStr] k ) text )
                ( string_push_str m `')` )
            }
            _ → {}
        }
    }
    ^ ( fail_str [i] co m )
}

@ check_key Coroutine co Value key → !i Value {
    ?? key {
        Nil → { ^ ( fail [i] co `table index is nil` ) }
        Num x → { ? ( float_is_nan x ) { ^ ( fail [i] co `table index is NaN` ) } {} }
        _ → {}
    }
    ^ @ !i Value { T 0 }
}

// obj[key] = v
@ __set_index inout Vm vm Coroutine co Value obj0 Value key Value v i at → !i Value {
    : ~ Value obj ( mem_dup obj0 )
    : ~ i tries 0
    ~ < tries MAX_META {
        : ~ Value mm @ Value { Nil }
        ?? obj {
            Tab t → {
                : Table tb ( rc_get [Table] t )
                ? ( is_nil ( tab_get tb key ) ) {
                    ?? . tb meta { T m → { = mm ( find_table_mm vm m EV_NEWINDEX ) } F → {} }
                } {}
                ? ( is_nil mm ) {
                    : i _ok \ ( check_key co key )
                    ( tab_set tb ( mem_dup key ) ( mem_dup v ) )
                    ^ @ !i Value { T GO_ON }
                } {}
            }
            _ → {
                = mm ( find_mm vm obj EV_NEWINDEX )
                ? ( is_nil mm ) { ^ ( __index_error vm co obj key ? == tries 0 at -1 ) } {}
            }
        }
        ? ( is_function mm ) {
            : i to ( co_get co CO_TOP )
            ( room co + to 5 )
            ( vec_put [Value] . co st + to 3 ( mem_dup v ) )
            ( vec_put [Value] . co st to mm )
            ( vec_put [Value] . co st + to 1 obj )
            ( vec_put [Value] . co st + to 2 ( mem_dup key ) )
            ^ ( call_at vm co to 3 0 K_VOID 0 0 0 )
        } {}
        = obj mm
        = tries + tries 1
    }
    ^ ( fail [i] co `'__newindex' chain too long; possibly a loop` )
}

// A number out of an operand: strings that read as one count too.
@ __coerce Value v → Value {
    ?? v {
        Str x → { ^ ( str_to_num x ) }
        Int x → { ^ @ Value { Int x } }
        Num x → { ^ @ Value { Num x } }
        _ → { ^ @ Value { Nil } }
    }
}

@ __is_number Value v → b { ^ ?? v { Int _x → T Num _x → T _ → F } }

: s NO_INTEGER `number has no integer representation`

// Two numbers' result; an error for a division by zero or a float with
// no integer value.
// (`strings`: the operands were strings. The reference then calculates in
// a library function, whose errors have no place in the program.)
@ __zero_error Coroutine co b strings s msg → !Value Value {
    ? strings { ^ @ !Value Value { F ( str_lit msg ) } } {}
    ^ ( fail [Value] co msg )
}

@ arith_nums Coroutine co i op Value a Value b2 b strings → !Value Value {
    ? ( is_bitop op ) {
        ?? ( to_int a ) {
            T x → ?? ( to_int b2 ) {
                T y → { ^ @ !Value Value { T ( arith_int op x y ) } }
                F → {}
            }
            F → {}
        }
        ^ ( fail [Value] co NO_INTEGER )
    } {}
    ?? ( num_pair a b2 ) {
        Ints x y → {
            ? == y 0 {
                ? == op A_IDIV { ^ ( __zero_error co strings `attempt to divide by zero` ) } {}
                ? == op A_MOD { ^ ( __zero_error co strings `attempt to perform 'n%0'` ) } {}
            } {}
            ^ @ !Value Value { T ( arith_int op x y ) }
        }
        Floats x y → { ^ @ !Value Value { T ( arith_flt op x y ) } }
        NotNums → { ^ @ !Value Value { T @ Value { Nil } } }
    }
}

// st[dst] = a op b, for operands the loop did not handle itself; ia and
// ib are their slots, for messages (-1: a constant).
@ __arith inout Vm vm Coroutine co i op Value a Value b2 i dst i ia i ib → !i Value {
    ? & ( __is_number a ) ( __is_number b2 ) {
        ? ( is_bitop op ) {
            : b first ?? ( to_int a ) { T _x → F F → T }
            : b second ?? ( to_int b2 ) { T _x → F F → T }
            ? | first second {
                : i at ? first ia ib
                : String m ( string_from `number` )
                ? >= at 0 { ( string_append m ( slot_info co at ) ) } {}
                ( string_push_str m ` has no integer representation` )
                ^ ( fail_str [i] co m )
            } {}
        } {}
        : Value r \ ( arith_nums co op a b2 F )
        ( vec_put [Value] . co st dst r )
        ^ @ !i Value { T GO_ON }
    } {}
    : b bits ( is_bitop op )
    // A string is a number here when it reads as one; no other operator
    // of its metatable is asked first, as the string library's would do
    // the same.
    ? ! bits {
        : Value na ( __coerce a )
        : Value nb ( __coerce b2 )
        ? ! | ( is_nil na ) ( is_nil nb ) {
            : Value r \ ( arith_nums co op na nb T )
            ( vec_put [Value] . co st dst r )
            ^ @ !i Value { T GO_ON }
        } {}
    } {}
    : ~ Value mm ( find_mm vm a op )
    ? ( is_nil mm ) { = mm ( find_mm vm b2 op ) } {}
    ? ! ( is_nil mm ) { ^ ( __call_mm vm co mm a b2 1 K_STORE dst 0 0 ) } {}
    : b first ! ( __is_number a )
    ? bits { ^ ( type_error [i] vm co `perform bitwise operation on` ? first a b2 ? first ia ib ) } {}
    ? | ( __is_string a ) ( __is_string b2 ) {
        : String m ( string_from `attempt to ` )
        ( string_push_str m ? == op A_ADD `add` ? == op A_SUB `sub` ? == op A_MUL `mul` ? == op A_DIV `div` ? == op A_MOD `mod` ? == op A_POW `pow` ? == op A_IDIV `idiv` `unm` )
        ( string_push_str m ` a '` )
        ( string_append m ( type_text vm a ) )
        ( string_push_str m `' with a '` )
        ( string_append m ( type_text vm b2 ) )
        ( string_push_str m `'` )
        ^ ( fail_str [i] co m )
    } {}
    ^ ( type_error [i] vm co `perform arithmetic on` ? first a b2 ? first ia ib )
}

@ __is_string Value v → b { ^ ?? v { Str _x → T _ → F } }

// st[dst] = st[from] .. … .. st[from + n - 1], from the right.
@ concat inout Vm vm Coroutine co i from i n0 i dst → !i Value {
    : ~ i n n0
    ~ > n 1 {
        // The strings and numbers at the end go together.
        : ~ i first + from n
        ~ & > first from ( __has_text ( slot co - first 1 ) ) { = first - first 1 }
        : i count - + from n first
        ? >= count 2 {
            : ~ i total 0
            : ~ i k first
            ~ < k + from n {
                ?? ( slot co k ) { Str x → { = total + total ( string_len . ( rc_get [LStr] x ) text ) } _ → { = total + total 24 } }
                = k + k 1
            }
            : String o ( string_with_cap total )
            = k first
            ~ < k + from n {
                ?? ( slot co k ) {
                    Str x → { ( string_append o . ( rc_get [LStr] x ) text ) }
                    Int x → { ( string_push_int o x ) }
                    _ → { ( string_append o ( to_text ( slot co k ) ) ) }
                }
                = k + k 1
            }
            ( vec_put [Value] . co st first ( str_of o ) )
            = n + - first from 1
            continue
        } {}
        : i l + from - n 2
        : Value a ( mem_dup ( slot co l ) )
        : Value c ( mem_dup ( slot co + l 1 ) )
        : ~ Value mm ( find_mm vm a EV_CONCAT )
        ? ( is_nil mm ) { = mm ( find_mm vm c EV_CONCAT ) } {}
        ? ( is_nil mm ) {
            : b first_ok ( __has_text a )
            ^ ( type_error [i] vm co `concatenate` ? first_ok c a ? first_ok + l 1 l )
        } {}
        : i at ( co_get co CO_TOP )
        : i go \ ( __call_mm vm co mm a c 1 K_CONCAT from l dst )
        ^ @ !i Value { T go }
    }
    ( __move co dst from )
    ^ @ !i Value { T GO_ON }
}

@ __has_text Value v → b { ^ ?? v { Str _x → T Int _x → T Num _x → T _ → F } }

@ __length inout Vm vm Coroutine co Value v i dst i at → !i Value {
    ?? v {
        Str x → {
            ( vec_put [Value] . co st dst @ Value { Int ( string_len . ( rc_get [LStr] x ) text ) } )
            ^ @ !i Value { T GO_ON }
        }
        _ → {}
    }
    : Value mm ( find_mm vm v EV_LEN )
    ? ! ( is_nil mm ) { ^ ( __call_mm vm co mm v v 1 K_STORE dst 0 0 ) } {}
    ?? v {
        Tab t → {
            ( vec_put [Value] . co st dst @ Value { Int ( tab_len ( rc_get [Table] t ) ) } )
            ^ @ !i Value { T GO_ON }
        }
        _ → { ^ ( type_error [i] vm co `get length of` v at ) }
    }
}

// Whether `==` of two values asks `__eq`: the metamethod, or nil.
@ eq_method Vm vm Value a Value c → Value {
    ?? a {
        Tab _x → ?? c {
            Tab _y → {
                : Value m ( metamethod vm a EV_EQ )
                ? ! ( is_nil m ) { ^ ( mem_dup m ) } {}
                ^ ( find_mm vm c EV_EQ )
            }
            _ → {}
        }
        _ → {}
    }
    ^ @ Value { Nil }
}

// Order of two strings, by their bytes.
@ str_cmp ( Rc LStr ) a ( Rc LStr ) c → i {
    ^ ( slice_bytes_cmp ( string_bytes . ( rc_get [LStr] a ) text ) ( string_bytes . ( rc_get [LStr] c ) text ) )
}

// a < c, or a <= c, without metamethods: 1, 0, or -1 when they have no
// order.
@ raw_less Value a Value c b or_eq → i {
    ?? a {
        Int x → ?? c {
            Int y → { ^ ? ? or_eq <= x y < x y 1 0 }
            Num y → { ^ ? ? or_eq ( int_le_flt x y ) ( int_lt_flt x y ) 1 0 }
            _ → {}
        }
        Num x → ?? c {
            Int y → { ^ ? ? or_eq ( flt_le_int x y ) ( flt_lt_int x y ) 1 0 }
            Num y → { ^ ? ? or_eq <= x y < x y 1 0 }
            _ → {}
        }
        Str x → ?? c {
            Str y → {
                : i r ( str_cmp x y )
                ^ ? ? or_eq <= r 0 < r 0 1 0
            }
            _ → {}
        }
        _ → {}
    }
    ^ -1
}

@ compare_error [A] Vm vm Coroutine co Value a Value c → !A Value { ^ ( fail_str [A] co ( __compare_text vm a c ) ) }

@ __compare_text Vm vm Value a Value c → String {
    : String ta ( type_text vm a )
    : String tc ( type_text vm c )
    : String m ( string_from `attempt to compare ` )
    ? ( string_eq ta tc ) {
        ( string_push_str m `two ` )
        ( string_append m ta )
        ( string_push_str m ` values` )
    } {
        ( string_append m ta )
        ( string_push_str m ` with ` )
        ( string_append m tc )
    }
    ^ m
}

// The jump of a comparison the loop did not decide itself.
@ __less inout Vm vm Coroutine co Value a Value c b or_eq i want i target → !i Value {
    : i r ( raw_less a c or_eq )
    ? >= r 0 {
        ? == r want {
            ( frame_put co - ( co_get co CO_DEPTH ) 1 F_PC target )
            ^ @ !i Value { T NEW_FRAME }
        } {}
        ^ @ !i Value { T GO_ON }
    } {}
    : i ev ? or_eq EV_LE EV_LT
    : ~ Value mm ( find_mm vm a ev )
    ? ( is_nil mm ) { = mm ( find_mm vm c ev ) } {}
    ? ( is_nil mm ) { ^ ( compare_error [i] vm co a c ) } {}
    ^ ( __call_mm vm co mm a c 1 K_JUMP want target 0 )
}

// a < c for library functions.
// a < c for a library function, whose own errors have no place in the
// program.
@ lib_less inout Vm vm Coroutine co Value a Value c → !b Value {
    : i r ( raw_less a c F )
    ? >= r 0 { ^ @ !b Value { T == r 1 } } {}
    : ~ Value mm ( find_mm vm a EV_LT )
    ? ( is_nil mm ) { = mm ( find_mm vm c EV_LT ) } {}
    ? ( is_nil mm ) { ^ @ !b Value { F ( str_of ( __compare_text vm a c ) ) } } {}
    ^ @ !b Value { T ( truthy \ ( call2 vm co mm a c ) ) }
}

@ less_than inout Vm vm Coroutine co Value a Value c b or_eq → !b Value {
    : i r ( raw_less a c or_eq )
    ? >= r 0 { ^ @ !b Value { T == r 1 } } {}
    : i ev ? or_eq EV_LE EV_LT
    : ~ Value mm ( find_mm vm a ev )
    ? ( is_nil mm ) { = mm ( find_mm vm c ev ) } {}
    ? ( is_nil mm ) { ^ ( compare_error [b] vm co a c ) } {}
    ^ @ !b Value { T ( truthy \ ( call2 vm co mm a c ) ) }
}

@ values_equal inout Vm vm Coroutine co Value a Value c → !b Value {
    ? ( raw_eq a c ) { ^ @ !b Value { T T } } {}
    : Value mm ( eq_method vm a c )
    ? ( is_nil mm ) { ^ @ !b Value { T F } } {}
    ^ @ !b Value { T ( truthy \ ( call2 vm co mm a c ) ) }
}

// obj[key] for library functions.
@ get_index inout Vm vm Coroutine co Value obj Value key → !Value Value {
    ?? obj {
        Tab t → {
            : Table tb ( rc_get [Table] t )
            : Value v ( tab_get tb key )
            ? ! ( is_nil v ) { ^ @ !Value Value { T ( mem_dup v ) } } {}
            ?? . tb meta { T _m → {} F → { ^ @ !Value Value { T @ Value { Nil } } } }
        }
        _ → {}
    }
    // The loop's own way, with a result slot of the caller's.
    : i at ( co_get co CO_TOP )
    ( room co + at 2 )
    ( co_put co CO_TOP + at 1 )
    : !i Value r ( through vm co ( co_get co CO_DEPTH ) ( __index vm co obj key at -1 ) )
    ( co_put co CO_TOP at )
    ?? r { T _go → {} F e → { ^ @ !Value Value { F e } } }
    ^ @ !Value Value { T ( mem_dup ( slot co at ) ) }
}

@ put_index inout Vm vm Coroutine co Value obj Value key Value v → !i Value {
    : i at ( co_get co CO_TOP )
    : !i Value r ( through vm co ( co_get co CO_DEPTH ) ( __set_index vm co obj key v -1 ) )
    ( co_put co CO_TOP at )
    ^ r
}

@ value_len inout Vm vm Coroutine co Value v → !Value Value {
    : i at ( co_get co CO_TOP )
    ( room co + at 2 )
    ( co_put co CO_TOP + at 1 )
    : !i Value r ( through vm co ( co_get co CO_DEPTH ) ( __length vm co v at -1 ) )
    ( co_put co CO_TOP at )
    ?? r { T _go → {} F e → { ^ @ !Value Value { F e } } }
    ^ @ !Value Value { T ( mem_dup ( slot co at ) ) }
}

// An operation started from a library function: when it pushed a frame,
// run it here.
@ through inout Vm vm Coroutine co i floor sink ! i Value started → !i Value {
    : i go ( __sig vm started )
    ? == go GO_ON { ^ @ !i Value { T 0 } } {}
    ? >= . vm depth MAX_NATIVE { ^ ( fail [i] co `C stack overflow` ) } {}
    = . vm depth + . vm depth 1
    ( co_put co CO_NNY + ( co_get co CO_NNY ) 1 )
    : !i Value r ( run vm co floor go )
    ( co_put co CO_NNY - ( co_get co CO_NNY ) 1 )
    = . vm depth - . vm depth 1
    ^ r
}

// ── Numeric loops ───────────────────────────────────────────────────

// Prepare the loop in slots r, r + 1, r + 2: integers count down in
// r + 1. T when it runs at least once.
@ __for_prep Vm vm Coroutine co i r → !b Value {
    : Value init ( mem_dup ( slot co r ) )
    : Value limit ( mem_dup ( slot co + r 1 ) )
    : Value step ( mem_dup ( slot co + r 2 ) )
    ?? init {
        Int x → ?? step {
            Int st → {
                ? == st 0 { ^ ( fail [b] co `'for' step is zero` ) } {}
                : ~ i lim 0
                ?? limit {
                    Int l → { = lim l }
                    _ → {
                        ?? ( to_num limit ) {
                            F → { ^ ( __for_error [b] vm co `limit` limit ) }
                            T l → {
                                ? ( float_is_nan l ) { ^ @ !b Value { T F } } {}
                                ? > st 0 {
                                    ? >= l 9223372036854775808.0 { = lim 0x7FFFFFFFFFFFFFFF } {
                                        ? < l -9223372036854775808.0 { ^ @ !b Value { T F } } {}
                                        = lim # i ( float_floor l )
                                    }
                                } {
                                    ? >= l 9223372036854775808.0 { ^ @ !b Value { T F } } {}
                                    ? < l -9223372036854775808.0 { = lim << 1 63 } { = lim # i ( float_ceil l ) }
                                }
                            }
                        }
                    }
                }
                ? ? > st 0 > x lim < x lim { ^ @ !b Value { T F } } {}
                : u64 span ? > st 0 - # u64 lim # u64 x - # u64 x # u64 lim
                : u64 by ? > st 0 # u64 st + # u64 - 0 + st 1 # u64 1
                ( vec_put [Value] . co st + r 1 @ Value { Int # i / span by } )
                ( vec_put [Value] . co st + r 3 @ Value { Int x } )
                ^ @ !b Value { T T }
            }
            _ → {}
        }
        _ → {}
    }
    ?? ( to_num limit ) {
        F → { ^ ( __for_error [b] vm co `limit` limit ) }
        T l → {
            ?? ( to_num step ) {
                F → { ^ ( __for_error [b] vm co `step` step ) }
                T st → {
                    ?? ( to_num init ) {
                        F → { ^ ( __for_error [b] vm co `initial value` init ) }
                        T x → {
                            ? == st 0.0 { ^ ( fail [b] co `'for' step is zero` ) } {}
                            ? ! ? > st 0.0 <= x l <= l x { ^ @ !b Value { T F } } {}
                            ( vec_put [Value] . co st r @ Value { Num x } )
                            ( vec_put [Value] . co st + r 1 @ Value { Num l } )
                            ( vec_put [Value] . co st + r 2 @ Value { Num st } )
                            ( vec_put [Value] . co st + r 3 @ Value { Num x } )
                            ^ @ !b Value { T T }
                        }
                    }
                }
            }
        }
    }
}

@ __for_error [A] Vm vm Coroutine co s what Value v → !A Value {
    : String m ( string_from `bad 'for' ` )
    ( string_push_str m what )
    ( string_push_str m ` (number expected, got ` )
    ( string_append m ( type_text vm v ) )
    ( string_push_char m 41 )
    ^ ( fail_str [A] co m )
}

// One more round of a loop over floats.
@ __for_float Coroutine co i r → b {
    ?? ( slot co r ) {
        Num x → ?? ( slot co + r 1 ) {
            Num l → ?? ( slot co + r 2 ) {
                Num st → {
                    : f y + x st
                    ? ? > st 0.0 <= y l <= l y {
                        ( vec_put [Value] . co st r @ Value { Num y } )
                        ( vec_put [Value] . co st + r 3 @ Value { Num y } )
                        ^ T
                    } {}
                }
                _ → {}
            }
            _ → {}
        }
        _ → {}
    }
    ^ F
}

// ── The loop ────────────────────────────────────────────────────────

@ __sig inout Vm vm sink ! i Value r → i {
    ?? r {
        T go → { ^ go }
        // (AGORA-1782: moved, `e` is taken for a view of the result.)
        F e → {
            = . vm err ( mem_dup e )
            ^ FAILED
        }
    }
}

@ make_closure ( Rc Proto ) p Closure around Coroutine co i base → ( Rc Closure ) {
    : ( Vec UpDesc ) ds . ( rc_get [Proto] p ) ups
    : i n ( vec_len [UpDesc] ds )
    : ( Vec ( Rc Value ) ) ups ( vec_with_cap [( Rc Value )] n )
    : ~ i k 0
    ~ < k n {
        : UpDesc d ( vec_at [UpDesc] ds k )
        ? . d in_stack {
            ?? ( slot co + base . d idx ) {
                Ref r → { ( vec_push [( Rc Value )] ups ( rc_clone [Value] r ) ) }
                _ → { ( vec_push [( Rc Value )] ups ( rc_new [Value] @ Value { Nil } ) ) }
            }
        } {
            ( vec_push [( Rc Value )] ups ( rc_clone [Value] ( vec_at [( Rc Value )] . around ups . d idx ) ) )
        }
        = k + k 1
    }
    ^ ( rc_new [Closure] @ Closure { ( rc_clone [Proto] p ) ups } )
}

// Arithmetic the loop does without a call: nil when the operands are not
// numbers, or the result is an error.
@ __quick i op Value a Value c → Value {
    ?? ( num_pair a c ) {
        Ints x y → {
            ? & == y 0 | == op A_MOD == op A_IDIV { ^ @ Value { Nil } } {}
            ^ ( arith_int op x y )
        }
        Floats x y → { ^ ( arith_flt op x y ) }
        NotNums → { ^ @ Value { Nil } }
    }
}

// ── One function for each instruction that may leave the loop ───────
//
// Each gives GO_ON, or what the loop leaves for; JUMP takes the
// instruction's jump. (AGORA-1781: with a `break` and a `continue` in
// every arm of the loop itself the compiler runs out of memory.)

: i JUMP 4

inline @ __op_get_tab_up inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value o ( rc_get [Value] ( vec_at [( Rc Value )] . ( rc_get [Closure] hc ) ups . q b ) )
    ?? o {
        Tab t → {
            ?? ( slice_at [Value] ks . q c ) {
                Str k → {
                    : Value x ( tab_get_str ( rc_get [Table] t ) k )
                    ? ! ( is_nil x ) { ( vec_put [Value] . co st + base . q a ( mem_dup x ) ) ^ GO_ON } {}
                }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup o )
    ^ ( __sig vm ( __index vm co obj ( slice_at [Value] ks . q c ) + base . q a - -2 . q b ) )
}

inline @ __op_set_tab_up inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( rc_get [Value] ( vec_at [( Rc Value )] . ( rc_get [Closure] hc ) ups . q a ) ) )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q c ) )
    ^ ( __sig vm ( __set_index vm co obj ( slice_at [Value] ks . q b ) x - -2 . q a ) )
}

inline @ __op_get_tab inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Tab t → {
            : Value x ( tab_get ( rc_get [Table] t ) ( vec_at [Value] . co st + base . q c ) )
            ? ! ( is_nil x ) { ( vec_put [Value] . co st + base . q a ( mem_dup x ) ) ^ GO_ON } {}
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    : Value key ( mem_dup ( vec_at [Value] . co st + base . q c ) )
    ^ ( __sig vm ( __index vm co obj key + base . q a + base . q b ) )
}

inline @ __op_get_field inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Tab t → {
            ?? ( slice_at [Value] ks . q c ) {
                Str k → {
                    : Value x ( tab_get_str ( rc_get [Table] t ) k )
                    ? ! ( is_nil x ) { ( vec_put [Value] . co st + base . q a ( mem_dup x ) ) ^ GO_ON } {}
                }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    ^ ( __sig vm ( __index vm co obj ( slice_at [Value] ks . q c ) + base . q a + base . q b ) )
}

inline @ __op_get_int inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Tab t → {
            : Value x ( tab_get_int ( rc_get [Table] t ) . q c )
            ? ! ( is_nil x ) { ( vec_put [Value] . co st + base . q a ( mem_dup x ) ) ^ GO_ON } {}
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    : Value key @ Value { Int . q c }
    ^ ( __sig vm ( __index vm co obj key + base . q a + base . q b ) )
}

inline @ __op_set_tab inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q a ) {
        Tab t → {
            : Table tb ( rc_get [Table] t )
            ?? . tb meta {
                F → {
                    ?? ( vec_at [Value] . co st + base . q b ) {
                        Int k → {
                            ( tab_set_int tb k ( mem_dup ( vec_at [Value] . co st + base . q c ) ) )
                            ^ GO_ON
                        }
                        Str k → {
                            ( tab_set_str tb k ( mem_dup ( vec_at [Value] . co st + base . q c ) ) )
                            ^ GO_ON
                        }
                        _ → {}
                    }
                }
                T _m → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( vec_at [Value] . co st + base . q a ) )
    : Value key ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q c ) )
    ^ ( __sig vm ( __set_index vm co obj key x + base . q a ) )
}

inline @ __op_set_field inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q a ) {
        Tab t → {
            : Table tb ( rc_get [Table] t )
            ?? . tb meta {
                F → {
                    ?? ( slice_at [Value] ks . q b ) {
                        Str k → {
                            ( tab_set_str tb k ( mem_dup ( vec_at [Value] . co st + base . q c ) ) )
                            ^ GO_ON
                        }
                        _ → {}
                    }
                }
                T _m → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( vec_at [Value] . co st + base . q a ) )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q c ) )
    ^ ( __sig vm ( __set_index vm co obj ( slice_at [Value] ks . q b ) x + base . q a ) )
}

inline @ __op_set_int inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q a ) {
        Tab t → {
            : Table tb ( rc_get [Table] t )
            ?? . tb meta {
                F → {
                    ( tab_set_int tb . q b ( mem_dup ( vec_at [Value] . co st + base . q c ) ) )
                    ^ GO_ON
                }
                T _m → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( vec_at [Value] . co st + base . q a ) )
    : Value key @ Value { Int . q b }
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q c ) )
    ^ ( __sig vm ( __set_index vm co obj key x + base . q a ) )
}

inline @ __op_self_op inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    : Value obj ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    ( vec_put [Value] . co st + + base . q a 1 ( mem_dup obj ) )
    ^ ( __sig vm ( __index vm co obj ( slice_at [Value] ks . q c ) + base . q a + base . q b ) )
}

inline @ __op_add inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Int x → {
            ?? ( vec_at [Value] . co st + base . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Int + x y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num + # f x y } ) ^ GO_ON }
                _ → {}
            }
        }
        Num x → {
            ?? ( vec_at [Value] . co st + base . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Num + x # f y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num + x y } ) ^ GO_ON }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith vm co A_ADD base q )
}

inline @ __op_sub inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Int x → {
            ?? ( vec_at [Value] . co st + base . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Int - x y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num - # f x y } ) ^ GO_ON }
                _ → {}
            }
        }
        Num x → {
            ?? ( vec_at [Value] . co st + base . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Num - x # f y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num - x y } ) ^ GO_ON }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith vm co A_SUB base q )
}

inline @ __op_mul inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Int x → {
            ?? ( vec_at [Value] . co st + base . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Int * x y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num * # f x y } ) ^ GO_ON }
                _ → {}
            }
        }
        Num x → {
            ?? ( vec_at [Value] . co st + base . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Num * x # f y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num * x y } ) ^ GO_ON }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith vm co A_MUL base q )
}

inline @ __op_div inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value r ( __quick A_DIV ( vec_at [Value] . co st + base . q b ) ( vec_at [Value] . co st + base . q c ) )
    ? ! ( is_nil r ) { ( vec_put [Value] . co st + base . q a r ) ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith vm co A_DIV base q )
}

inline @ __op_mod inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value r ( __quick A_MOD ( vec_at [Value] . co st + base . q b ) ( vec_at [Value] . co st + base . q c ) )
    ? ! ( is_nil r ) { ( vec_put [Value] . co st + base . q a r ) ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith vm co A_MOD base q )
}

inline @ __op_i_div inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value r ( __quick A_IDIV ( vec_at [Value] . co st + base . q b ) ( vec_at [Value] . co st + base . q c ) )
    ? ! ( is_nil r ) { ( vec_put [Value] . co st + base . q a r ) ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith vm co A_IDIV base q )
}

inline @ __op_arith inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith vm co . q d base q )
}

inline @ __op_add_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Int x → {
            ?? ( slice_at [Value] ks . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Int + x y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num + # f x y } ) ^ GO_ON }
                _ → {}
            }
        }
        Num x → {
            ?? ( slice_at [Value] ks . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Num + x # f y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num + x y } ) ^ GO_ON }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith_k vm co A_ADD base q ( slice_at [Value] ks . q c ) )
}

inline @ __op_sub_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Int x → {
            ?? ( slice_at [Value] ks . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Int - x y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num - # f x y } ) ^ GO_ON }
                _ → {}
            }
        }
        Num x → {
            ?? ( slice_at [Value] ks . q c ) {
                Int y → { ( vec_put [Value] . co st + base . q a @ Value { Num - x # f y } ) ^ GO_ON }
                Num y → { ( vec_put [Value] . co st + base . q a @ Value { Num - x y } ) ^ GO_ON }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith_k vm co A_SUB base q ( slice_at [Value] ks . q c ) )
}

inline @ __op_mul_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value r ( __quick A_MUL ( vec_at [Value] . co st + base . q b ) ( slice_at [Value] ks . q c ) )
    ? ! ( is_nil r ) { ( vec_put [Value] . co st + base . q a r ) ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith_k vm co A_MUL base q ( slice_at [Value] ks . q c ) )
}

inline @ __op_div_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value r ( __quick A_DIV ( vec_at [Value] . co st + base . q b ) ( slice_at [Value] ks . q c ) )
    ? ! ( is_nil r ) { ( vec_put [Value] . co st + base . q a r ) ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith_k vm co A_DIV base q ( slice_at [Value] ks . q c ) )
}

inline @ __op_mod_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value r ( __quick A_MOD ( vec_at [Value] . co st + base . q b ) ( slice_at [Value] ks . q c ) )
    ? ! ( is_nil r ) { ( vec_put [Value] . co st + base . q a r ) ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith_k vm co A_MOD base q ( slice_at [Value] ks . q c ) )
}

inline @ __op_i_div_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Value r ( __quick A_IDIV ( vec_at [Value] . co st + base . q b ) ( slice_at [Value] ks . q c ) )
    ? ! ( is_nil r ) { ( vec_put [Value] . co st + base . q a r ) ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith_k vm co A_IDIV base q ( slice_at [Value] ks . q c ) )
}

inline @ __op_arith_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    ^ ( __slow_arith_k vm co . q d base @ Ins { . q op . q a . q b . q c 0 } ( slice_at [Value] ks . q c ) )
}

inline @ __op_unm inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Int x → { ( vec_put [Value] . co st + base . q a @ Value { Int - 0 x } ) ^ GO_ON }
        Num x → { ( vec_put [Value] . co st + base . q a @ Value { Num ~ x } ) ^ GO_ON }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    ^ ( __sig vm ( __arith vm co A_UNM x x + base . q a + base . q b + base . q b ) )
}

inline @ __op_b_not inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q b ) {
        Int x → { ( vec_put [Value] . co st + base . q a @ Value { Int ~ x } ) ^ GO_ON }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    ^ ( __sig vm ( __arith vm co A_BNOT x x + base . q a + base . q b + base . q b ) )
}

inline @ __op_len inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    ^ ( __sig vm ( __length vm co x + base . q a + base . q b ) )
}

inline @ __op_concat inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    ? != 0 ( vec_at [i] . vm opts VO_GC ) { ( maybe_collect vm co ) } {}
    ^ ( __sig vm ( concat vm co + base . q b . q c + base . q a ) )
}

inline @ __op_eq inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : b same ( raw_eq ( vec_at [Value] . co st + base . q a ) ( vec_at [Value] . co st + base . q b ) )
    ? ! same {
        : Value mm ( eq_method vm ( vec_at [Value] . co st + base . q a ) ( vec_at [Value] . co st + base . q b ) )
        ? ! ( is_nil mm ) {
            ( frame_put co top F_PC pc )
            : Value x ( mem_dup ( vec_at [Value] . co st + base . q a ) )
            : Value y ( mem_dup ( vec_at [Value] . co st + base . q b ) )
            ^ ( __sig vm ( __call_mm vm co mm x y 1 K_JUMP . q c . q d 0 ) )
        } {}
    } {}
    ? == same != 0 . q c { ^ JUMP } {}
    ^ GO_ON
}

inline @ __op_lt inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q a ) {
        Int x → {
            ?? ( vec_at [Value] . co st + base . q b ) {
                Int y → { ? == < x y != 0 . q c { ^ JUMP } {} ^ GO_ON }
                _ → {}
            }
        }
        Num x → {
            ?? ( vec_at [Value] . co st + base . q b ) {
                Num y → { ? == < x y != 0 . q c { ^ JUMP } {} ^ GO_ON }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q a ) )
    : Value y ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    ^ ( __sig vm ( __less vm co x y F . q c . q d ) )
}

inline @ __op_le inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ?? ( vec_at [Value] . co st + base . q a ) {
        Int x → {
            ?? ( vec_at [Value] . co st + base . q b ) {
                Int y → { ? == <= x y != 0 . q c { ^ JUMP } {} ^ GO_ON }
                _ → {}
            }
        }
        Num x → {
            ?? ( vec_at [Value] . co st + base . q b ) {
                Num y → { ? == <= x y != 0 . q c { ^ JUMP } {} ^ GO_ON }
                _ → {}
            }
        }
        _ → {}
    }
    ( frame_put co top F_PC pc )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q a ) )
    : Value y ( mem_dup ( vec_at [Value] . co st + base . q b ) )
    ^ ( __sig vm ( __less vm co x y T . q c . q d ) )
}

inline @ __op_lt_k inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : i r ( __order_k . q op ( vec_at [Value] . co st + base . q a ) ( slice_at [Value] ks . q b ) )
    ? >= r 0 { ? == r . q c { ^ JUMP } {} ^ GO_ON } {}
    ( frame_put co top F_PC pc )
    : Value x ( mem_dup ( vec_at [Value] . co st + base . q a ) )
    : Value y ( mem_dup ( slice_at [Value] ks . q b ) )
    ?? . q op {
        LtK → { ^ ( __sig vm ( __less vm co x y F . q c . q d ) ) }
        LeK → { ^ ( __sig vm ( __less vm co x y T . q c . q d ) ) }
        GtK → { ^ ( __sig vm ( __less vm co y x F . q c . q d ) ) }
        _ → { ^ ( __sig vm ( __less vm co y x T . q c . q d ) ) }
    }
    ^ GO_ON
}

inline @ __op_call inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : i nregs . ( rc_get [Proto] . ( rc_get [Closure] hc ) proto ) nregs
    ( frame_put co top F_PC pc )
    : i f + base . q a
    : i n ? < . q b 0 - - ( co_get co CO_OPEN ) f 1 . q b
    : i r2 ( __sig vm ( call_at vm co f n . q c K_LUA 0 0 0 ) )
    ? != r2 GO_ON { ^ r2 } {}
    ( co_put co CO_TOP + base nregs )
    ^ GO_ON
}

inline @ __op_tail_call inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    : i f + base . q a
    : i n ? < . q b 0 - - ( co_get co CO_OPEN ) f 1 . q b
    ^ ( __sig vm ( __tail_call vm co f n ) )
}

// Close the variable in slot t, after which the instruction runs again
// for the next one: also when a library function has closed it at once.
@ __close_next inout Vm vm Coroutine co i t i at → i {
    : i sig ( __sig vm ( __call_close vm co t at @ Value { Nil } K_VOID ) )
    ^ ? == sig GO_ON NEW_FRAME sig
}

inline @ __op_return inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : i r + base . q a
    : i n ? < . q b 0 - ( co_get co CO_OPEN ) r . q b
    ? != 0 . q c {
        // Close what is pending first; this instruction
        // runs again after each one.
        : i held ( frame_get co top F_Y )
        : i m ? > held 0 - held 1 n
        : i nt ( vec_len [i] . co tbc )
        ? & > nt 0 >= ( vec_at [i] . co tbc - nt 1 ) base {
            ( frame_put co top F_Y + m 1 )
            ( frame_put co top F_PC - pc 1 )
            : i t ( vec_at [i] . co tbc - nt 1 )
            ( vec_truncate [i] . co tbc - nt 1 )
            : i above ? > + r m ( co_get co CO_TOP ) + r m ( co_get co CO_TOP )
            ^ ( __close_next vm co t above )
        } {}
        ( __leave_lua co r m )
        ^ NEW_FRAME
    } {}
    ( __leave_lua co r n )
    ^ NEW_FRAME
}

inline @ __op_return0 inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( __leave_lua co base 0 ) ^ NEW_FRAME
    ^ GO_ON
}

inline @ __op_return1 inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( __leave_lua co + base . q a 1 ) ^ NEW_FRAME
    ^ GO_ON
}

inline @ __op_for_prep inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    ( frame_put co top F_PC pc )
    ?? ( __for_prep vm co + base . q a ) {
        T go → { ? ! go { ^ JUMP } {} }
        F e → { = . vm err e ^ FAILED }
    }
    ^ GO_ON
}

inline @ __op_t_for_call inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : i nregs . ( rc_get [Proto] . ( rc_get [Closure] hc ) proto ) nregs
    ( frame_put co top F_PC pc )
    : i r + base . q a
    ( __move co + r 4 r )
    ( __move co + r 5 + r 1 )
    ( __move co + r 6 + r 2 )
    : i r2 ( __sig vm ( call_at vm co + r 4 2 . q b K_LUA 0 0 0 ) )
    ? != r2 GO_ON { ^ r2 } {}
    ( co_put co CO_TOP + base nregs )
    ^ GO_ON
}

inline @ __op_tbc inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] hc ) proto )
    : i r + base . q a
    ? ( truthy ( vec_at [Value] . co st r ) ) {
        ? ( is_nil ( metamethod vm ( vec_at [Value] . co st r ) EV_CLOSE ) ) {
            ( frame_put co top F_PC pc )
            = . vm err ( __not_closable co p r base pc )
            ^ FAILED
        } {}
        ( vec_push [i] . co tbc r )
    } {}
    ^ GO_ON
}

inline @ __op_close inout Vm vm Coroutine co ( Slice Value ) ks ( Rc Closure ) hc i base i top i pc Ins q → i {
    : i nt ( vec_len [i] . co tbc )
    ? & > nt 0 >= ( vec_at [i] . co tbc - nt 1 ) + base . q a {
        ( frame_put co top F_PC - pc 1 )
        : i t ( vec_at [i] . co tbc - nt 1 )
        ( vec_truncate [i] . co tbc - nt 1 )
        ^ ( __close_next vm co t ( co_get co CO_TOP ) )
    } {}
    ^ GO_ON
}

// An interrupt (^C) is an error in the code that runs, at its next jump
// back: T when there is one. Once it is seen, the next ends the process.
// (Long library functions look too.)
@ interrupted Vm vm → b {
    : i sig ( vec_at [i] . vm opts VO_INTERRUPT )
    ? <= sig 0 { ^ < sig 0 } {}
    ? ! ( signal_pending sig ) { ^ F } {}
    ( signal_clear sig )
    ( vec_put [i] . vm opts VO_INTERRUPT -1 )
    ^ T
}

@ __poll inout Vm vm Coroutine co i top i pc → i {
    ? ! ( interrupted vm ) { ^ GO_ON } {}
    ( vec_put [i] . vm opts VO_INTERRUPT 0 )
    ( frame_put co top F_PC + pc 1 )
    ^ ( __sig vm ( fail [i] co `interrupted!` ) )
}

// Run the frames of a coroutine down to `floor`: 0 when they are done, 1
// when the coroutine yielded. `start` is what the call before came to.
@ run inout Vm vm Coroutine co i floor i start → !i Value {
    : ~ i sig start
    // Jumps back, of which every 1024th looks for an interrupt.
    : ~ i turns 0
    ~ T {
        ? == sig YIELDED { ^ @ !i Value { T 1 } } {}
        ? == sig FAILED {
            ? ! ( __catch vm co floor ) {
                : Value e ( mem_dup . vm err )
                ^ @ !i Value { F e }
            } {}
            = sig ( __sig vm ( __close_failed vm co ) )
            continue
        } {}
        : i depth ( co_get co CO_DEPTH )
        ? <= depth floor { ^ @ !i Value { T 0 } } {}
        : i top - depth 1
        ? ! ( __lua_frame co top ) {
            = sig ( __sig vm ( __continue vm co ) )
            continue
        } {}
        : i base ( frame_get co top F_BASE )
        : ( Rc Closure ) hc ( frame_closure co top )
        // (AGORA-1792: a handle of its own, and the closure read anew at
        // each use: any call that may reach a closure's upvalues ends
        // the borrows of every closure.)
        : ( Rc Proto ) hp ( rc_clone [Proto] . ( rc_get [Closure] hc ) proto )
        : Proto p ( rc_get [Proto] hp )
        : ( Slice Ins ) code ( slice_from_vec [Ins] . p code )
        : ( Slice Value ) ks ( slice_from_vec [Value] . p ks )
        : ~ i pc ( frame_get co top F_PC )
        ( co_put co CO_TOP + base . p nregs )
        = sig GO_ON
        : b hooked != 0 ( co_get co CO_HOOKED )
        ? hooked {
            = sig ( __sig vm ( hook_enter vm co top pc ) )
            ? != sig GO_ON { continue } {}
        } {}
        ~ T {
            ? hooked {
                ( frame_put co top F_PC + pc 1 )
                = sig ( __sig vm ( hook_step vm co top pc ) )
                ? != sig GO_ON { break } {}
            } {}
            : Ins q ( slice_at [Ins] code pc )
            = pc + pc 1
            ?? . q op {
                Move → { ( vec_put [Value] . co st + base . q a ( vec_at [Value] . co st + base . q b ) ) }
                LoadK → { ( vec_put [Value] . co st + base . q a ( slice_at [Value] ks . q b ) ) }
                LoadI → { ( vec_put [Value] . co st + base . q a @ Value { Int . q b } ) }
                LoadNil → { ( __nil_out co + base . q a + + base . q a . q b ) }
                LoadBool → { ( vec_put [Value] . co st + base . q a @ Value { Bool != 0 . q b } ) }
                MkRef → {
                    : Value x ( mem_dup ( vec_at [Value] . co st + base . q a ) )
                    ( vec_put [Value] . co st + base . q a @ Value { Ref ( rc_new [Value] x ) } )
                }
                GetRef → {
                    ?? ( vec_at [Value] . co st + base . q b ) {
                        Ref r → {
                            : Value x ( mem_dup ( rc_get [Value] r ) )
                            ( vec_put [Value] . co st + base . q a x )
                        }
                        _ → {}
                    }
                }
                SetRef → {
                    ?? ( vec_at [Value] . co st + base . q a ) {
                        Ref r → { ( rc_set [Value] r ( mem_dup ( vec_at [Value] . co st + base . q b ) ) ) }
                        _ → {}
                    }
                }
                GetUp → {
                    : Value x ( mem_dup ( rc_get [Value] ( vec_at [( Rc Value )] . ( rc_get [Closure] hc ) ups . q b ) ) )
                    ( vec_put [Value] . co st + base . q a x )
                }
                SetUp → { ( rc_set [Value] ( vec_at [( Rc Value )] . ( rc_get [Closure] hc ) ups . q a ) ( mem_dup ( vec_at [Value] . co st + base . q b ) ) ) }
                GetTabUp → { = sig ( __op_get_tab_up vm co ks hc base top pc q ) }
                SetTabUp → { = sig ( __op_set_tab_up vm co ks hc base top pc q ) }
                GetTab → { = sig ( __op_get_tab vm co ks hc base top pc q ) }
                GetField → { = sig ( __op_get_field vm co ks hc base top pc q ) }
                GetInt → { = sig ( __op_get_int vm co ks hc base top pc q ) }
                SetTab → { = sig ( __op_set_tab vm co ks hc base top pc q ) }
                SetField → { = sig ( __op_set_field vm co ks hc base top pc q ) }
                SetInt → { = sig ( __op_set_int vm co ks hc base top pc q ) }
                NewTab → {
                    ( vec_put [Value] . co st + base . q a @ Value { Tab ( tab_new . q b . q c ) } )
                    ? != 0 ( vec_at [i] . vm opts VO_GC ) {
                        ( frame_put co top F_PC pc )
                        ( maybe_collect vm co )
                    } {}
                }
                SelfOp → { = sig ( __op_self_op vm co ks hc base top pc q ) }
                SetList → {
                    ?? ( vec_at [Value] . co st + base . q a ) {
                        Tab t → {
                            : Table tb ( rc_get [Table] t )
                            : i r + base . q a
                            : i n ? < . q b 0 - - ( co_get co CO_OPEN ) r 1 . q b
                            : ~ i k 1
                            ~ <= k n {
                                ( tab_set_int tb + . q c k ( mem_dup ( vec_at [Value] . co st + r k ) ) )
                                = k + k 1
                            }
                        }
                        _ → {}
                    }
                }
                Add → { = sig ( __op_add vm co ks hc base top pc q ) }
                Sub → { = sig ( __op_sub vm co ks hc base top pc q ) }
                Mul → { = sig ( __op_mul vm co ks hc base top pc q ) }
                Div → { = sig ( __op_div vm co ks hc base top pc q ) }
                Mod → { = sig ( __op_mod vm co ks hc base top pc q ) }
                IDiv → { = sig ( __op_i_div vm co ks hc base top pc q ) }
                Arith → { = sig ( __op_arith vm co ks hc base top pc q ) }
                AddK → { = sig ( __op_add_k vm co ks hc base top pc q ) }
                SubK → { = sig ( __op_sub_k vm co ks hc base top pc q ) }
                MulK → { = sig ( __op_mul_k vm co ks hc base top pc q ) }
                DivK → { = sig ( __op_div_k vm co ks hc base top pc q ) }
                ModK → { = sig ( __op_mod_k vm co ks hc base top pc q ) }
                IDivK → { = sig ( __op_i_div_k vm co ks hc base top pc q ) }
                ArithK → { = sig ( __op_arith_k vm co ks hc base top pc q ) }
                Unm → { = sig ( __op_unm vm co ks hc base top pc q ) }
                BNot → { = sig ( __op_b_not vm co ks hc base top pc q ) }
                Not → { ( vec_put [Value] . co st + base . q a @ Value { Bool ! ( truthy ( vec_at [Value] . co st + base . q b ) ) } ) }
                Len → { = sig ( __op_len vm co ks hc base top pc q ) }
                Concat → { = sig ( __op_concat vm co ks hc base top pc q ) }
                Jmp → {
                    ? < . q d pc { = turns + turns 1 ? == 0 & turns 1023 { = sig ( __poll vm co top . q d ) } {} } {}
                    = pc . q d
                }
                Test → {
                    ? == ( truthy ( vec_at [Value] . co st + base . q a ) ) != 0 . q b {
                        ? < . q d pc { = turns + turns 1 ? == 0 & turns 1023 { = sig ( __poll vm co top . q d ) } {} } {}
                        = pc . q d
                    } {}
                }
                TestSet → {
                    ? == ( truthy ( vec_at [Value] . co st + base . q b ) ) != 0 . q c {
                        ( vec_put [Value] . co st + base . q a ( vec_at [Value] . co st + base . q b ) )
                        = pc . q d
                    } {}
                }
                Eq → {
                    : i r ( __op_eq vm co ks hc base top pc q )
                    ? == r JUMP { = pc . q d } { = sig r }
                }
                EqK → { ? == ( raw_eq ( vec_at [Value] . co st + base . q a ) ( slice_at [Value] ks . q b ) ) != 0 . q c { = pc . q d } {} }
                Lt → {
                    : i r ( __op_lt vm co ks hc base top pc q )
                    ? == r JUMP { = pc . q d } { = sig r }
                }
                Le → {
                    : i r ( __op_le vm co ks hc base top pc q )
                    ? == r JUMP { = pc . q d } { = sig r }
                }
                LtK | LeK | GtK | GeK → {
                    : i r ( __op_lt_k vm co ks hc base top pc q )
                    ? == r JUMP { = pc . q d } { = sig r }
                }
                Call → { = sig ( __op_call vm co ks hc base top pc q ) }
                TailCall → { = sig ( __op_tail_call vm co ks hc base top pc q ) }
                Return → { = sig ( __op_return vm co ks hc base top pc q ) }
                Return0 → { = sig ( __op_return0 vm co ks hc base top pc q ) }
                Return1 → { = sig ( __op_return1 vm co ks hc base top pc q ) }
                ForPrep → {
                    : i r ( __op_for_prep vm co ks hc base top pc q )
                    ? == r JUMP { = pc . q d } { = sig r }
                }
                ForLoop → {
                    : i r + base . q a
                    ?? ( vec_at [Value] . co st r ) {
                        Int x → {
                            ?? ( vec_at [Value] . co st + r 1 ) {
                                Int n → {
                                    ? != n 0 {
                                        ?? ( vec_at [Value] . co st + r 2 ) {
                                            Int s2 → {
                                                = turns + turns 1
                                                ? == 0 & turns 1023 { = sig ( __poll vm co top . q d ) } {}
                                                ( vec_put [Value] . co st + r 1 @ Value { Int - n 1 } )
                                                ( vec_put [Value] . co st r @ Value { Int + x s2 } )
                                                ( vec_put [Value] . co st + r 3 @ Value { Int + x s2 } )
                                                = pc . q d
                                            }
                                            _ → {}
                                        }
                                    } {}
                                }
                                _ → {}
                            }
                        }
                        _ → { ? ( __for_float co r ) { = pc . q d } {} }
                    }
                }
                TForCall → { = sig ( __op_t_for_call vm co ks hc base top pc q ) }
                TForLoop → {
                    : i r + base . q a
                    ? ! ( is_nil ( vec_at [Value] . co st + r 4 ) ) {
                        ( __move co + r 2 + r 4 )
                        = pc . q d
                    } {}
                }
                MkClosure → {
                    ? != 0 ( vec_at [i] . vm opts VO_GC ) {
                        ( frame_put co top F_PC pc )
                        ( maybe_collect vm co )
                    } {}
                    : ( Rc Closure ) c ( make_closure ( vec_at [( Rc Proto )] . p protos . q b ) ( rc_get [Closure] hc ) co base )
                    ( vec_put [Value] . co st + base . q a @ Value { Fun c } )
                }
                Vararg → {
                    : i nv ( frame_get co top F_X )
                    : i w ? < . q b 0 nv . q b
                    : i r + base . q a
                    ( room co + r w )
                    : ~ i k 0
                    ~ & < k w < k nv {
                        ( __move co + r k + - - base 1 nv k )
                        = k + k 1
                    }
                    ( __nil_out co + r k + r w )
                    ( co_put co CO_OPEN + r w )
                }
                Tbc → { = sig ( __op_tbc vm co ks hc base top pc q ) }
                Close → { = sig ( __op_close vm co ks hc base top pc q ) }
            }
            ? != sig GO_ON { break } {}
        }
    }
}

@ __not_closable Coroutine co Proto p i r i base i pc → Value {
    : String m ( string_from `variable '` )
    ( string_append m ?? ( __local_name p - r base pc ) { T n → n F → ( string_from `?` ) } )
    ( string_push_str m `' got a non-closable value` )
    : String o ( where co 1 )
    ( string_append o m )
    ^ ( str_of o )
}

@ __order_k Op op Value a Value k → i {
    ?? a {
        Int x → ?? k {
            Int y → {
                ^ ?? op {
                    LtK → ? < x y 1 0
                    LeK → ? <= x y 1 0
                    GtK → ? > x y 1 0
                    _ → ? >= x y 1 0
                }
            }
            _ → { ^ -1 }
        }
        Num x → ?? k {
            Num y → {
                ^ ?? op {
                    LtK → ? < x y 1 0
                    LeK → ? <= x y 1 0
                    GtK → ? > x y 1 0
                    _ → ? >= x y 1 0
                }
            }
            _ → { ^ -1 }
        }
        _ → { ^ -1 }
    }
}

@ __slow_arith inout Vm vm Coroutine co i op i base Ins q → i {
    : Value a ( mem_dup ( slot co + base . q b ) )
    : Value c ( mem_dup ( slot co + base . q c ) )
    ^ ( __sig vm ( __arith vm co op a c + base . q a + base . q b + base . q c ) )
}

@ __slow_arith_k inout Vm vm Coroutine co i op i base Ins q Value k → i {
    : Value a ( mem_dup ( slot co + base . q b ) )
    ? != 0 . q d { ^ ( __sig vm ( __arith vm co op k a + base . q a -1 + base . q b ) ) } {}
    ^ ( __sig vm ( __arith vm co op a k + base . q a + base . q b -1 ) )
}

// The top frame returns n values from slot r on.
@ __leave_lua Coroutine co i r i n → v {
    : i t - ( co_get co CO_DEPTH ) 1
    : i want ( frame_get co t F_WANT )
    : i f ( frame_get co t F_SLOT )
    ( co_put co CO_DEPTH t )
    ? & == n 1 == want 1 { ( __move co f r ) ^ } {}
    ( move_results co r n f want )
}

// `return f(…)`: the frame gives its place to the called function.
@ __tail_call inout Vm vm Coroutine co i f i n → !i Value {
    ?? ( slot co f ) {
        Fun _c → {}
        _ → {
            // Not a Lua function: call it, then return what it gave.
            : i go \ ( call_at vm co f n -1 K_LUA 0 0 0 )
            ? != go GO_ON { ^ @ !i Value { T go } } {}
            ( __leave_lua co f - ( co_get co CO_OPEN ) f )
            ^ @ !i Value { T NEW_FRAME }
        }
    }
    : i t - ( co_get co CO_DEPTH ) 1
    : i to ( frame_get co t F_SLOT )
    : i want ( frame_get co t F_WANT )
    : ~ i k 0
    ~ <= k n { ( __move co + to k + f k ) = k + k 1 }
    ( co_put co CO_DEPTH t )
    : i go \ ( call_at vm co to n want K_LUA 0 0 0 )
    ? == go NEW_FRAME { ( frame_put co - ( co_get co CO_DEPTH ) 1 F_Z 1 ) } {}
    ^ @ !i Value { T go }
}

// ── Hooks ───────────────────────────────────────────────────────────

// Call the hook function for an event, when it is asked for.
@ hook_event inout Vm vm Coroutine co i mask s name i line → !i Value {
    : ( Vec i ) hk . co hook
    ? | == 0 & mask ( vec_at [i] hk HK_MASK ) != 0 ( vec_at [i] hk HK_BUSY ) { ^ @ !i Value { T GO_ON } } {}
    : Value f ( mem_dup ( vec_at [Value] . co hookf 0 ) )
    : ( Vec Value ) args ( vec_new [Value] )
    ( vec_push [Value] args ( str_lit name ) )
    ( vec_push [Value] args ? >= line 0 @ Value { Int line } @ Value { Nil } )
    // The values an open call left stay where they are.
    : i open ( co_get co CO_OPEN )
    : i top ( co_get co CO_TOP )
    : i fnslot ( co_get co CO_FN )
    ( room co + ? > open top open top 8 )
    ( co_put co CO_TOP ? > open top open top )
    ( vec_put [i] hk HK_BUSY 1 )
    : !i Value r ( call_unframed vm co f args 0 IN_HOOK )
    ( vec_put [i] . co hook HK_BUSY 0 )
    ( co_put co CO_TOP top )
    ( co_put co CO_OPEN open )
    ( co_put co CO_FN fnslot )
    ?? r {
        T _x → { ^ @ !i Value { T GO_ON } }
        F e → { ^ @ !i Value { F e } }
    }
}

// As call_value, without a level of its own for the caller.
@ call_unframed inout Vm vm Coroutine co Value f ( Vec Value ) args i want i mark → !i Value {
    ? >= . vm depth MAX_NATIVE { ^ ( fail [i] co `C stack overflow` ) } {}
    : i at ( co_get co CO_TOP )
    : i n ( vec_len [Value] args )
    ( room co + + at n 2 )
    ( vec_put [Value] . co st at ( mem_dup f ) )
    : ~ i k 0
    ~ < k n {
        ( vec_put [Value] . co st + + at 1 k ( vec_at [Value] args k ) )
        = k + k 1
    }
    : i floor ( co_get co CO_DEPTH )
    = . vm depth + . vm depth 1
    ( co_put co CO_NNY + ( co_get co CO_NNY ) 1 )
    : i go ( __sig vm ( call_at vm co at n want K_LUA 0 0 0 ) )
    ? == go NEW_FRAME { ( frame_put co floor F_Z mark ) } {}
    : !i Value r ? == go GO_ON @ !i Value { T 0 } ( run vm co floor go )
    ( co_put co CO_NNY - ( co_get co CO_NNY ) 1 )
    = . vm depth - . vm depth 1
    ?? r { T _x → { ^ @ !i Value { T at } } F e → { ^ @ !i Value { F e } } }
}

// The values that a call or a return hands over: the first one, counted
// as `debug.getlocal` counts, and how many.
@ hook_transfer Coroutine co i first i n → v {
    // (The hook function's own calls are none of its business.)
    ? != 0 ( vec_at [i] . co hook HK_BUSY ) { ^ } {}
    ( vec_put [i] . co hook HK_FTRANSFER first )
    ( vec_put [i] . co hook HK_NTRANSFER n )
}

// The loop begins, or goes on with, the frame on top.
@ hook_enter inout Vm vm Coroutine co i top i pc → !i Value {
    : ( Vec i ) hk . co hook
    ? > pc 0 {
        // Back from a call: the line is not a new one.
        ( vec_put [i] hk HK_LINE ( frame_line co top ) )
        ( vec_put [i] hk HK_PC - pc 1 )
        ^ @ !i Value { T GO_ON }
    } {}
    ( vec_put [i] hk HK_LINE -1 )
    ( vec_put [i] hk HK_PC -1 )
    : ( Rc Closure ) c ( frame_closure co top )
    ( hook_transfer co 1 . ( rc_get [Proto] . ( rc_get [Closure] c ) proto ) nparams )
    ^ ( hook_event vm co HM_CALL ? != 0 ( frame_get co top F_Z ) `tail call` `call` -1 )
}

// Before the instruction at pc; the frame's pc is past it.
@ hook_step inout Vm vm Coroutine co i top i pc → !i Value {
    : ( Vec i ) hk . co hook
    : i mask ( vec_at [i] hk HK_MASK )
    ? != 0 ( vec_at [i] hk HK_BUSY ) { ^ @ !i Value { T GO_ON } } {}
    ? != 0 & mask HM_COUNT {
        : i left - ( vec_at [i] hk HK_LEFT ) 1
        ( vec_put [i] hk HK_LEFT left )
        ? <= left 0 {
            ( vec_put [i] hk HK_LEFT ( vec_at [i] hk HK_COUNT ) )
            : i _c \ ( hook_event vm co HM_COUNT `count` -1 )
        } {}
    } {}
    : ( Rc Closure ) c ( frame_closure co top )
    : Proto p ( rc_get [Proto] . ( rc_get [Closure] c ) proto )
    : Ins q ( vec_at [Ins] . p code pc )
    : Op op . q op
    ? != 0 & mask HM_LINE {
        : i line ? < pc ( vec_len [i] . p lines ) ( vec_at [i] . p lines pc ) -1
        : b box ?? op { MkRef → T _ → F }
        : i was ( vec_at [i] . co hook HK_PC )
        ? ! box {
            : b fresh | | < was 0 <= pc was != line ( vec_at [i] . co hook HK_LINE )
            ( vec_put [i] . co hook HK_LINE line )
            ( vec_put [i] . co hook HK_PC pc )
            ? fresh { : i _l \ ( hook_event vm co HM_LINE `line` line ) } {}
            // (The hook's own code moved them.)
            ( vec_put [i] . co hook HK_LINE line )
            ( vec_put [i] . co hook HK_PC pc )
        } {}
    } {}
    ?? op {
        Return | Return0 | Return1 → {
            // (Not while variables wait to be closed: the instruction runs
            // again after each.)
            : i nt ( vec_len [i] . co tbc )
            : i last ? > nt 0 ( vec_at [i] . co tbc - nt 1 ) -1
            : b waits >= last ( frame_get co top F_BASE )
            ? & ! waits != 0 & mask HM_RETURN {
                : i first + 1 . q a
                : i held ( frame_get co top F_Y )
                : i open - - ( co_get co CO_OPEN ) ( frame_get co top F_BASE ) . q a
                : i m ?? op { Return0 → 0 Return1 → 1 _ → ? > held 0 - held 1 ? < . q b 0 open . q b }
                ( hook_transfer co first m ) : i _r \ ( hook_event vm co HM_RETURN `return` -1 ) } {}
        }
        _ → {}
    }
    ^ @ !i Value { T GO_ON }
}

// These import this file for its types and constants, so they come last.
$ `gc.nu`
$ `dbglib.nu`
$ `lib.nu`
