// lib.nu — the standard library's front: arguments, the basic functions,
// coroutines, and which function does what.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/core/io.nu`
$ `vm.nu`
$ `gc.nu`
$ `parse.nu`
$ `gen.nu`
$ `dump.nu`
$ `strlib.nu`
$ `tablib.nu`
$ `oslib.nu`
$ `dbglib.nu`

// ── Arguments ───────────────────────────────────────────────────────

@ arg_error [A] Vm vm Coroutine co i k s msg → !A Value {
    : VarName n ( call_name co ( co_get co CO_DEPTH ) )
    : ~ i num k
    : String m ( string_from `bad argument #` )
    ? != 0 ( nurl_str_eq . n kind `method` ) {
        = num - k 1
        ? == num 0 {
            : String o ( string_from `calling '` )
            ( string_append o . n name )
            ( string_push_str o `' on bad self` )
            ^ ( fail_str [A] co o )
        } {}
    } {}
    ( string_push_int m num )
    ( string_push_str m ` to '` )
    ? > ( string_len . n name ) 0 { ( string_append m . n name ) } { ( string_append m ( running_name vm co ) ) }
    ( string_push_str m `' (` )
    ( string_push_str m msg )
    ( string_push_char m 41 )
    ^ ( fail_str [A] co m )
}

// The library's own name for the running function.
@ running_name Vm vm Coroutine co → String {
    : String g ( global_name vm ( slot co ( co_get co CO_FN ) ) )
    ^ ? == 0 ( string_len g ) ( string_from `?` ) g
}

@ arg_type_error [A] Vm vm Coroutine co i b i n i k s want → !A Value {
    : String m ( string_from want )
    ( string_push_str m ` expected, got ` )
    ? > k n { ( string_push_str m `no value` ) } { ( string_append m ( type_text vm ( slot co - + b k 1 ) ) ) }
    ^ ( arg_error [A] vm co k ( string_data m ) )
}

// Argument k, counted from 1; nil when there is none.
@ arg Coroutine co i b i n i k → Value {
    ? > k n { ^ @ Value { Nil } } {}
    ^ ( slot co - + b k 1 )
}

@ need_any Vm vm Coroutine co i b i n i k → !v Value {
    ? > k n { ^ ( arg_error [v] vm co k `value expected` ) } {}
    ^ @ !v Value { T 0 }
}

@ arg_int Vm vm Coroutine co i b i n i k → !i Value {
    : Value v ( arg co b n k )
    ?? v { Int x → { ^ @ !i Value { T x } } _ → {} }
    ?? ( to_int v ) { T x → { ^ @ !i Value { T x } } F → {} }
    ?? ( to_num v ) {
        T _x → { ^ ( arg_error [i] vm co k `number has no integer representation` ) }
        F → {}
    }
    ^ ( arg_type_error [i] vm co b n k `number` )
}

@ opt_int Vm vm Coroutine co i b i n i k i other → !i Value {
    ? ( is_nil ( arg co b n k ) ) { ^ @ !i Value { T other } } {}
    ^ ( arg_int vm co b n k )
}

@ arg_flt Vm vm Coroutine co i b i n i k → !f Value {
    ?? ( to_num ( arg co b n k ) ) { T x → { ^ @ !f Value { T x } } F → {} }
    ^ ( arg_type_error [f] vm co b n k `number` )
}

// A string argument; a number is one too.
@ arg_str Vm vm Coroutine co i b i n i k → !( Rc LStr ) Value {
    : Value v ( arg co b n k )
    ?? v {
        Str x → { ^ @ !( Rc LStr ) Value { T ( rc_clone [LStr] x ) } }
        Int _x → { ^ @ !( Rc LStr ) Value { T ( lstr_new ( to_text v ) ) } }
        Num _x → { ^ @ !( Rc LStr ) Value { T ( lstr_new ( to_text v ) ) } }
        _ → { ^ ( arg_type_error [( Rc LStr )] vm co b n k `string` ) }
    }
}

@ arg_tab Vm vm Coroutine co i b i n i k → !( Rc Table ) Value {
    ?? ( arg co b n k ) {
        Tab t → { ^ @ !( Rc Table ) Value { T ( rc_clone [Table] t ) } }
        _ → { ^ ( arg_type_error [( Rc Table )] vm co b n k `table` ) }
    }
}

@ arg_fun Vm vm Coroutine co i b i n i k → !Value Value {
    : Value v ( arg co b n k )
    ? ! ( is_function v ) { ^ ( arg_type_error [Value] vm co b n k `function` ) } {}
    ^ @ !Value Value { T ( mem_dup v ) }
}

@ push_ret inout Vm vm sink Value v → v { ( vec_push [Value] . vm rets v ) }

// nil and a message: how functions that may fail say so.
@ nil_and inout Vm vm sink String msg → !Ret Value {
    ( push_ret vm @ Value { Nil } )
    ( push_ret vm ( str_of msg ) )
    ^ ( many )
}

@ yes_no b x → !Ret Value { ^ ( one @ Value { Bool x } ) }

@ int_ret i x → !Ret Value { ^ ( one @ Value { Int x } ) }

@ flt_ret f x → !Ret Value { ^ ( one @ Value { Num x } ) }

@ str_ret sink String t → !Ret Value { ^ ( one ( str_of t ) ) }

// ── tostring ────────────────────────────────────────────────────────

@ tostring inout Vm vm Coroutine co Value v → !String Value {
    ?? v {
        Str x → { ^ @ !String Value { T ( string_clone . ( rc_get [LStr] x ) text ) } }
        Int _x → { ^ @ !String Value { T ( to_text v ) } }
        Num _x → { ^ @ !String Value { T ( to_text v ) } }
        _ → {}
    }
    : Value mm ( find_mm vm v EV_TOSTRING )
    ? ! ( is_nil mm ) {
        : Value r \ ( call1 vm co mm v )
        ?? r {
            Str x → { ^ @ !String Value { T ( string_clone . ( rc_get [LStr] x ) text ) } }
            Int _x → { ^ @ !String Value { T ( to_text r ) } }
            Num _x → { ^ @ !String Value { T ( to_text r ) } }
            _ → { ^ ( fail [String] co `'__tostring' must return a string` ) }
        }
    } {}
    ?? ( metamethod vm v EV_NAME ) {
        Str x → {
            : String plain ( to_text v )
            : String o ( string_clone . ( rc_get [LStr] x ) text )
            : i at ( nurl_str_find ( string_data plain ) `:` )
            ( string_push_window o ( string_bytes plain ) at - ( string_len plain ) at )
            ^ @ !String Value { T o }
        }
        _ → {}
    }
    ^ @ !String Value { T ( to_text v ) }
}

// ── Chunks ──────────────────────────────────────────────────────────

// A chunk's name as messages show it.
@ chunk_id String name → String {
    : i c ( string_get name 0 )
    ? | == c 61 == c 64 {
        : i n - ( string_len name ) 1
        ? <= n 59 { ^ ( string_substr name 1 n ) } {}
        ? == c 61 { ^ ( string_substr name 1 59 ) } {}
        : String o ( string_from `...` )
        ( string_append o ( string_substr name - ( string_len name ) 56 56 ) )
        ^ o
    } {}
    : i nl ( nurl_str_find ( string_data name ) `\n` )
    : String o ( string_from `[string "` )
    : i room 45
    ? & < nl 0 < ( string_len name ) room { ( string_append o name ) } {
        : ~ i n ? >= nl 0 nl ( string_len name )
        ? > n room { = n room } {}
        ( string_append o ( string_substr name 0 n ) )
        ( string_push_str o `...` )
    }
    ( string_push_str o `"]` )
    ^ o
}

@ compile inout Vm vm sink String src String name Value env → !Value String {
    : String id ( chunk_id name )
    : ( Rc Table ) strings ( tab_new 0 64 )
    : FuncAst f \ ( parse_chunk src ( string_clone id ) strings )
    : ( Rc Proto ) p \ ( gen_function f ( lstr_new ( string_clone name ) ) ( lstr_new id ) )
    ^ @ !Value String { T ( __main_closure p env ) }
}

// A chunk's function: its first upvalue is the environment.
@ __main_closure sink ( Rc Proto ) p Value env → Value {
    : ( Vec ( Rc Value ) ) ups ( vec_new [( Rc Value )] )
    : i n ( vec_len [UpDesc] . ( rc_get [Proto] p ) ups )
    : ~ i k 0
    ~ < k n {
        ( vec_push [( Rc Value )] ups ( rc_new [Value] ? == k 0 ( mem_dup env ) @ Value { Nil } ) )
        = k + k 1
    }
    ^ @ Value { Fun ( rc_new [Closure] @ Closure { p ups } ) }
}

@ globals_value Vm vm → Value { ^ @ Value { Tab ( rc_clone [Table] . vm globals ) } }

@ __load inout Vm vm Coroutine co i b i n → !Ret Value {
    : Value v ( mem_dup ( arg co b n 1 ) )
    : ~ String src ( string_new )
    : ~ String name ( string_from `=(load)` )
    ?? v {
        Str x → { = src ( string_clone . ( rc_get [LStr] x ) text ) = name ( string_clone src ) }
        Int _x → { = src ( to_text v ) = name ( string_clone src ) }
        Num _x → { = src ( to_text v ) = name ( string_clone src ) }
        _ → {
            : Value f \ ( arg_fun vm co b n 1 )
            : ( Vec Value ) noargs ( vec_new [Value] )
            ~ T {
                ?? ( try_value vm co f noargs 1 ) {
                    F e → {
                        ( push_ret vm @ Value { Nil } )
                        ( push_ret vm e )
                        ^ ( many )
                    }
                    T at → {
                        ?? ( slot co at ) {
                            Nil → { break }
                            Str x → {
                                : String t . ( rc_get [LStr] x ) text
                                ? == ( string_len t ) 0 { break } {}
                                ( string_append src t )
                            }
                            _ → { ^ ( nil_and vm ( string_from `reader function must return a string` ) ) }
                        }
                    }
                }
            }
        }
    }
    ? ! ( is_nil ( arg co b n 2 ) ) {
        : ( Rc LStr ) nm \ ( arg_str vm co b n 2 )
        = name ( string_clone . ( rc_get [LStr] nm ) text )
    } {}
    : ~ String mode ( string_from `bt` )
    ? ! ( is_nil ( arg co b n 3 ) ) {
        : ( Rc LStr ) x \ ( arg_str vm co b n 3 )
        = mode ( string_clone . ( rc_get [LStr] x ) text )
    } {}
    : Value env ? >= n 4 ( mem_dup ( arg co b n 4 ) ) ( globals_value vm )
    ^ ( compiled vm src name mode env )
}

@ load_text inout Vm vm sink String src String name String mode Value env → !Value String {
    : b binary ( is_dump ( string_bytes src ) )
    ? ! ( string_contains mode ? binary `b` `t` ) {
        : String m ( string_from `attempt to load a ` )
        ( string_push_str m ? binary `binary` `text` )
        ( string_push_str m ` chunk (mode is '` )
        ( string_append m mode )
        ( string_push_str m `')` )
        ^ @ !Value String { F m }
    } {}
    ? binary {
        : ( Rc Proto ) p \ ( undump_function ( string_bytes src ) ( chunk_id name ) )
        ^ @ !Value String { T ( __main_closure p env ) }
    } {}
    ^ ( compile vm src name env )
}

@ compiled inout Vm vm sink String src String name String mode Value env → !Ret Value {
    ?? ( load_text vm src name mode env ) {
        T f → { ^ ( one f ) }
        F e → { ^ ( nil_and vm e ) }
    }
}

// A file's text, or a message.
@ read_source String path → !String String {
    ?? ( read_file_bytes ( string_data path ) ) {
        T bytes → { ^ @ !String String { T ( string_from_vec bytes ) } }
        F _e → {
            : String m ( string_from `cannot open ` )
            ( string_append m path )
            ^ @ !String String { F m }
        }
    }
}

// (An empty path is the standard input.)
@ load_file inout Vm vm String path String mode Value env → !Value String {
    : b std == 0 ( string_len path )
    : String src ? std ( stdin_rest vm ) \ ( read_source path )
    : String name ( string_from ? std `=stdin` `@` )
    ( string_append name path )
    // A byte order mark, and a first line that starts with # before a
    // binary chunk, are not the chunk's.
    : ( Slice u ) t ( string_bytes src )
    : ~ i from 0
    ? & & == ( slice_byte t 0 ) 0xEF == ( slice_byte t 1 ) 0xBB == ( slice_byte t 2 ) 0xBF { = from 3 } {}
    ? == ( slice_byte t from ) 35 {
        : ~ i k from
        ~ & < k ( slice_len [u] t ) != ( slice_byte t k ) 10 { = k + k 1 }
        = from ? == ( slice_byte t + k 1 ) 27 + k 1 k
    } {}
    : String body ( string_from_slice t from - ( slice_len [u] t ) from )
    ^ ( load_text vm body name mode env )
}

// `dofile`'s function, or the message of what is wrong with the file.
@ file_function inout Vm vm Coroutine co i b i n → !!Value String Value {
    : ~ String path ( string_new )
    ? ! ( is_nil ( arg co b n 1 ) ) {
        : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
        = path ( string_clone . ( rc_get [LStr] x ) text )
    } {}
    : Value env ( globals_value vm )
    ^ @ !!Value String Value { T ( load_file vm path ( string_from `bt` ) env ) }
}

// ── Basic functions ─────────────────────────────────────────────────

@ __base inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        Type → {
            \ ( need_any vm co b n 1 )
            ^ ( str_ret ( string_from ( type_name ( arg co b n 1 ) ) ) )
        }
        Print → {
            : ~ i k 1
            ~ <= k n {
                : Value v ( mem_dup ( arg co b n k ) )
                : String t \ ( tostring vm co v )
                ? > k 1 { ( nurl_print `\t` ) } {}
                ( write_string t )
                = k + k 1
            }
            ( nurl_print `\n` )
            ( flush )
            ^ ( none )
        }
        ToString → {
            \ ( need_any vm co b n 1 )
            : Value v ( mem_dup ( arg co b n 1 ) )
            ?? v { Str _x → { ^ ( one v ) } _ → {} }
            ^ ( str_ret \ ( tostring vm co v ) )
        }
        ToNumber → { ^ ( __tonumber vm co b n ) }
        Assert → {
            \ ( need_any vm co b n 1 )
            ? ( truthy ( arg co b n 1 ) ) {
                : ~ i k 1
                ~ <= k n { ( push_ret vm ( mem_dup ( arg co b n k ) ) ) = k + k 1 }
                ^ ( many )
            } {}
            ? >= n 2 { ^ @ !Ret Value { F ( mem_dup ( arg co b n 2 ) ) } } {}
            ^ ( fail [Ret] co `assertion failed!` )
        }
        Error → {
            : Value v ( mem_dup ( arg co b n 1 ) )
            : i level \ ( opt_int vm co b n 2 1 )
            ?? v {
                Str x → {
                    ? > level 0 {
                        : String o ( where co level )
                        ( string_append o . ( rc_get [LStr] x ) text )
                        ^ @ !Ret Value { F ( str_of o ) }
                    } {}
                }
                _ → {}
            }
            ^ @ !Ret Value { F v }
        }
        GetMeta → {
            \ ( need_any vm co b n 1 )
            : Value v ( arg co b n 1 )
            : Value guard ( metamethod vm v EV_METATABLE )
            ? ! ( is_nil guard ) { ^ ( one ( mem_dup guard ) ) } {}
            ?? ( meta_of vm v ) {
                T m → { ^ ( one @ Value { Tab ( rc_clone [Table] m ) } ) }
                F → { ^ ( one @ Value { Nil } ) }
            }
        }
        SetMeta → {
            : ( Rc Table ) t \ ( arg_tab vm co b n 1 )
            : Value m ( mem_dup ( arg co b n 2 ) )
            : Value tv @ Value { Tab ( rc_clone [Table] t ) }
            ?? m {
                Nil → { ? < n 2 { ^ ( arg_type_error [Ret] vm co b n 2 `nil or table` ) } {} }
                Tab _x → {}
                _ → { ^ ( arg_type_error [Ret] vm co b n 2 `nil or table` ) }
            }
            ? ! ( is_nil ( metamethod vm tv EV_METATABLE ) ) { ^ ( fail [Ret] co `cannot change a protected metatable` ) } {}
            ?? m {
                Tab x → { ( tab_set_meta t @ ?( Rc Table ) { T ( rc_clone [Table] x ) } ) }
                _ → { ( tab_set_meta t @ ?( Rc Table ) { F } ) }
            }
            ?? m {
                Tab x → {
                    ? ! ( is_nil ( table_mm vm x EV_MODE ) ) { ( vec_put [i] . vm opts VO_GC 1 ) } {}
                    ? & & ! ( is_nil ( table_mm vm x EV_GC ) ) == 0 . ( rc_get [Table] t ) flags == 0 ( vec_at [i] . vm opts VO_CLOSING ) {
                        ( vec_put [i] . vm opts VO_GC 1 )
                        ( set_finalized t T )
                        ( vec_push [( Rc Table )] . vm finalize ( rc_clone [Table] t ) )
                    } {}
                }
                _ → {}
            }
            ^ ( one tv )
        }
        RawEqual → {
            \ ( need_any vm co b n 1 )
            \ ( need_any vm co b n 2 )
            ^ ( yes_no ( raw_eq ( arg co b n 1 ) ( arg co b n 2 ) ) )
        }
        RawGet → {
            : ( Rc Table ) t \ ( arg_tab vm co b n 1 )
            \ ( need_any vm co b n 2 )
            ^ ( one ( mem_dup ( tab_get ( rc_get [Table] t ) ( arg co b n 2 ) ) ) )
        }
        RawSet → {
            : ( Rc Table ) t \ ( arg_tab vm co b n 1 )
            \ ( need_any vm co b n 2 )
            \ ( need_any vm co b n 3 )
            : i _ok \ ( check_key co ( arg co b n 2 ) )
            ( tab_set ( rc_get [Table] t ) ( mem_dup ( arg co b n 2 ) ) ( mem_dup ( arg co b n 3 ) ) )
            ^ ( one @ Value { Tab t } )
        }
        RawLen → {
            ?? ( arg co b n 1 ) {
                Tab t → { ^ ( int_ret ( tab_len ( rc_get [Table] t ) ) ) }
                Str x → { ^ ( int_ret ( string_len . ( rc_get [LStr] x ) text ) ) }
                _ → { ^ ( arg_error [Ret] vm co 1 `table or string expected` ) }
            }
        }
        Next → {
            : ( Rc Table ) t \ ( arg_tab vm co b n 1 )
            : Table tb ( rc_get [Table] t )
            : i p ( tab_after tb ( arg co b n 2 ) )
            ? < p 0 { ^ ( fail [Ret] co `invalid key to 'next'` ) } {}
            : i q ( tab_scan tb p )
            ? < q 0 { ^ ( one @ Value { Nil } ) } {}
            ( push_ret vm ( mem_dup ( tab_key_at tb q ) ) )
            ( push_ret vm ( mem_dup ( tab_val_at tb q ) ) )
            ^ ( many )
        }
        Pairs → {
            // (One with `__pairs` is `call_at`'s.)
            \ ( need_any vm co b n 1 )
            : ( Rc Table ) _t \ ( arg_tab vm co b n 1 )
            ( push_ret vm @ Value { Nat @ Fn { Next } } )
            ( push_ret vm ( mem_dup ( arg co b n 1 ) ) )
            ( push_ret vm @ Value { Nil } )
            ^ ( many )
        }
        IPairs → {
            \ ( need_any vm co b n 1 )
            ( push_ret vm @ Value { Nat @ Fn { IPairsIter } } )
            ( push_ret vm ( mem_dup ( arg co b n 1 ) ) )
            ( push_ret vm @ Value { Int 0 } )
            ^ ( many )
        }
        IPairsIter → {
            : i k + 1 \ ( arg_int vm co b n 2 )
            : Value t ( mem_dup ( arg co b n 1 ) )
            : Value v \ ( get_index vm co t @ Value { Int k } )
            ? ( is_nil v ) { ^ ( one @ Value { Nil } ) } {}
            ( push_ret vm @ Value { Int k } )
            ( push_ret vm v )
            ^ ( many )
        }
        Select → {
            ?? ( arg co b n 1 ) {
                Str x → { ? == 35 ( string_get . ( rc_get [LStr] x ) text 0 ) { ^ ( int_ret - n 1 ) } {} }
                _ → {}
            }
            : ~ i k \ ( arg_int vm co b n 1 )
            ? < k 0 { = k + n k } { ? > k n { = k n } {} }
            ? < k 1 { ^ ( arg_error [Ret] vm co 1 `index out of range` ) } {}
            ~ < k n { ( push_ret vm ( mem_dup ( arg co b n + k 1 ) ) ) = k + k 1 }
            ^ ( many )
        }
        Load → { ^ ( __load vm co b n ) }
        LoadFile → {
            : ~ String path ( string_new )
            ? ! ( is_nil ( arg co b n 1 ) ) {
                : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
                = path ( string_clone . ( rc_get [LStr] x ) text )
            } {}
            : Value env ? >= n 3 ( mem_dup ( arg co b n 3 ) ) ( globals_value vm )
            : ~ String mode ( string_from `bt` )
            ? ! ( is_nil ( arg co b n 2 ) ) {
                : ( Rc LStr ) y \ ( arg_str vm co b n 2 )
                = mode ( string_clone . ( rc_get [LStr] y ) text )
            } {}
            ?? ( load_file vm path mode env ) {
                T f → { ^ ( one f ) }
                F e → { ^ ( nil_and vm e ) }
            }
        }
        CollectGarbage → { ^ ( __collect vm co b n ) }
        Warn → {
            : ~ i k 1
            ~ | <= k n == k 1 { : ( Rc LStr ) _x \ ( arg_str vm co b n k ) = k + k 1 }
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : String t . ( rc_get [LStr] x ) text
            ? & == n 1 == 64 ( string_get t 0 ) {
                ? != 0 ( nurl_str_eq ( string_data t ) `@on` ) { ( vec_put [i] . vm opts VO_WARN 1 ) } {}
                ? != 0 ( nurl_str_eq ( string_data t ) `@off` ) { ( vec_put [i] . vm opts VO_WARN 0 ) } {}
                ^ ( none )
            } {}
            ? != 0 ( vec_at [i] . vm opts VO_WARN ) {
                ( nurl_eprint `Lua warning: ` )
                = k 1
                ~ <= k n {
                    : ( Rc LStr ) y \ ( arg_str vm co b n k )
                    ( nurl_eprint ( string_data . ( rc_get [LStr] y ) text ) )
                    = k + k 1
                }
                ( nurl_eprint `\n` )
            } {}
            ^ ( none )
        }
        Require → { ^ ( __require vm co b n ) }
        SearchPath → { ^ ( __searchpath vm co b n ) }
        SearchPreload | SearchLua | SearchC | SearchRoot → { ^ ( __searcher vm co fn b n ) }
        LoadLib → {
            ( push_ret vm @ Value { Nil } )
            ( push_ret vm ( str_lit `dynamic libraries not enabled; check your Lua installation` ) )
            ( push_ret vm ( str_lit `absent` ) )
            ^ ( many )
        }
        _ → { ^ ( fail [Ret] co `not implemented` ) }
    }
}

// The results a call left from slot `at` on.
@ give_results inout Vm vm Coroutine co i at → !Ret Value {
    : i end ( co_get co CO_OPEN )
    : ~ i k at
    ~ < k end { ( push_ret vm ( mem_dup ( slot co k ) ) ) = k + k 1 }
    ^ ( many )
}

@ __tonumber inout Vm vm Coroutine co i b i n → !Ret Value {
    ? ( is_nil ( arg co b n 2 ) ) {
        \ ( need_any vm co b n 1 )
        ?? ( arg co b n 1 ) {
            Int x → { ^ ( int_ret x ) }
            Num x → { ^ ( flt_ret x ) }
            Str x → { ^ ( one ( str_to_num x ) ) }
            _ → { ^ ( one @ Value { Nil } ) }
        }
    } {}
    : i radix \ ( arg_int vm co b n 2 )
    ?? ( arg co b n 1 ) {
        Str x → {
            ? | < radix 2 > radix 36 { ^ ( arg_error [Ret] vm co 2 `base out of range` ) } {}
            : ( Slice u ) t ( string_bytes . ( rc_get [LStr] x ) text )
            : ~ i k 0
            : ~ i e ( slice_len [u] t )
            ~ & < k e ( ch_space ( slice_byte t k ) ) { = k + k 1 }
            ~ & < k e ( ch_space ( slice_byte t - e 1 ) ) { = e - e 1 }
            : ~ b neg F
            ? | == ( slice_byte t k ) 45 == ( slice_byte t k ) 43 { = neg == ( slice_byte t k ) 45 = k + k 1 } {}
            ? >= k e { ^ ( one @ Value { Nil } ) } {}
            : ~ i v 0
            ~ < k e {
                : i c ( slice_byte t k )
                : i d ? ( ch_digit c ) - c 48 ? ( ch_alpha c ) - | c 32 87 99
                ? >= d radix { ^ ( one @ Value { Nil } ) } {}
                = v + * v radix d
                = k + k 1
            }
            ^ ( int_ret ? neg - 0 v v )
        }
        _ → { ^ ( arg_type_error [Ret] vm co b n 1 `string` ) }
    }
}

@ __collect inout Vm vm Coroutine co i b i n → !Ret Value {
    // From now on what the program makes is counted.
    ( vec_put [i] . vm opts VO_GC 1 )
    : ~ String what ( string_from `collect` )
    ? ! ( is_nil ( arg co b n 1 ) ) {
        : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
        = what ( string_clone . ( rc_get [LStr] x ) text )
    } {}
    : s w ( string_data what )
    // (Not from a finalizer, nor while the state is closed.)
    ? != 0 + ( vec_at [i] . vm opts VO_COLLECTING ) ( vec_at [i] . vm opts VO_CLOSING ) { ^ ( one @ Value { Nil } ) } {}
    ? != 0 ( nurl_str_eq w `step` ) { ^ ( yes_no ( step vm co \ ( opt_int vm co b n 2 0 ) ) ) } {}
    ? != 0 ( nurl_str_eq w `collect` ) {
        ( vec_put [i] . vm opts VO_DUE 0 )
        ( collect vm co )
        ( rc_collect )
        ^ ( int_ret 0 )
    } {}
    ? != 0 ( nurl_str_eq w `count` ) {
        ^ ( flt_ret / # f ( heap_size vm ) 1024.0 )
    } {}
    ? != 0 ( nurl_str_eq w `isrunning` ) { ^ ( yes_no == 0 ( vec_at [i] . vm opts VO_STOPPED ) ) } {}
    ? | != 0 ( nurl_str_eq w `incremental` ) != 0 ( nurl_str_eq w `generational` ) {
        // There is one collector; the mode is only remembered.
        : b was != 0 ( vec_at [i] . vm opts VO_GENERATIONAL )
        ( vec_put [i] . vm opts VO_GENERATIONAL ? != 0 ( nurl_str_eq w `generational` ) 1 0 )
        ^ ( str_ret ( string_from ? was `generational` `incremental` ) )
    } {}
    ? | | != 0 ( nurl_str_eq w `stop` ) != 0 ( nurl_str_eq w `restart` ) | != 0 ( nurl_str_eq w `setpause` ) != 0 ( nurl_str_eq w `setstepmul` ) {
        ? != 0 ( nurl_str_eq w `stop` ) { ( vec_put [i] . vm opts VO_STOPPED 1 ) } {}
        ? != 0 ( nurl_str_eq w `restart` ) { ( vec_put [i] . vm opts VO_STOPPED 0 ) } {}
        ^ ( int_ret 100 )
    } {}
    : String m ( string_from `invalid option '` )
    ( string_append m what )
    ( string_push_char m 39 )
    ^ ( arg_error [Ret] vm co 1 ( string_data m ) )
}

// The file of a module: the first of a path's templates that can be
// read, or what was tried.
@ search_path String name String path String sep String rep → !String String {
    : String fname ? > ( string_len sep ) 0 ( string_replace name ( string_data sep ) ( string_data rep ) ) ( string_clone name )
    : String tried ( string_new )
    : ( Vec String ) parts ( string_split path `;` )
    ~ x parts {
        : String file ( string_replace x `?` ( string_data fname ) )
        ?? ( pfile_open ( string_data file ) PFILE_READ ) {
            T _f → { ^ @ !String String { T file } }
            F _e → {}
        }
        ? > ( string_len tried ) 0 { ( string_push_str tried `\n\t` ) } {}
        ( string_push_str tried `no file '` )
        ( string_append tried file )
        ( string_push_str tried `'` )
    }
    ^ @ !String String { F tried }
}

@ __package_field Vm vm s name → Value {
    : ( Rc LStr ) pk ( lstr_new ( string_from `package` ) )
    : Table loaded ( rc_get [Table] . vm loaded )
    ?? ( tab_get_str loaded pk ) {
        Tab p → {
            : Value k ( str_lit name )
            : Table pt ( rc_get [Table] p )
            ^ ( mem_dup ( tab_get pt k ) )
        }
        _ → {}
    }
    ^ @ Value { Nil }
}

@ __searcher inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    : ( Rc LStr ) name \ ( arg_str vm co b n 1 )
    : String nt . ( rc_get [LStr] name ) text
    ?? fn {
        SearchPreload → {
            ?? ( __package_field vm `preload` ) {
                Tab p → {
                    : Value f ( mem_dup ( tab_get_str ( rc_get [Table] p ) name ) )
                    ? ! ( is_nil f ) {
                        ( push_ret vm f )
                        ( push_ret vm ( str_lit `:preload:` ) )
                        ^ ( many )
                    } {}
                }
                _ → {}
            }
            : String m ( string_from `no field package.preload['` )
            ( string_append m nt )
            ( string_push_str m `']` )
            ^ ( str_ret m )
        }
        SearchC | SearchRoot → {
            : i dot ( nurl_str_find ( string_data nt ) `.` )
            : b root ?? fn { SearchRoot → T _ → F }
            ? & root < dot 0 { ^ ( none ) } {}
            : String base ? root ( string_substr nt 0 dot ) ( string_clone nt )
            ?? ( __package_field vm `cpath` ) {
                Str path → {
                    ?? ( search_path base . ( rc_get [LStr] path ) text ( string_from `.` ) ( string_from `/` ) ) {
                        F tried → { ^ ( str_ret tried ) }
                        T file → {
                            : String m ( string_from `error loading module '` )
                            ( string_append m nt )
                            ( string_push_str m `' from file '` )
                            ( string_append m file )
                            ( string_push_str m `':\n\tdynamic libraries not enabled; check your Lua installation` )
                            ^ ( fail_str [Ret] co m )
                        }
                    }
                }
                _ → { ^ ( fail [Ret] co `'package.cpath' must be a string` ) }
            }
        }
        _ → {
            ?? ( __package_field vm `path` ) {
                Str path → {
                    ?? ( search_path nt . ( rc_get [LStr] path ) text ( string_from `.` ) ( string_from `/` ) ) {
                        F tried → { ^ ( str_ret tried ) }
                        T file → {
                            : Value env ( globals_value vm )
                            ?? ( load_file vm file ( string_from `bt` ) env ) {
                                T f → {
                                    ( push_ret vm f )
                                    ( push_ret vm ( str_of file ) )
                                    ^ ( many )
                                }
                                F e → {
                                    : String m ( string_from `error loading module '` )
                                    ( string_append m nt )
                                    ( string_push_str m `' from file '` )
                                    ( string_append m file )
                                    ( string_push_str m `':\n\t` )
                                    ( string_append m e )
                                    ^ ( fail_str [Ret] co m )
                                }
                            }
                        }
                    }
                }
                _ → { ^ ( fail [Ret] co `'package.path' must be a string` ) }
            }
        }
    }
}

@ __require inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) name \ ( arg_str vm co b n 1 )
    : Value old ( mem_dup ( tab_get_str ( rc_get [Table] . vm loaded ) name ) )
    ? ( truthy old ) { ^ ( one old ) } {}
    : Value searchers ( __package_field vm `searchers` )
    : String tried ( string_new )
    : ~ i k 1
    ~ T {
        : ~ Value s2 @ Value { Nil }
        ?? searchers {
            Tab t → { = s2 ( mem_dup ( tab_get_int ( rc_get [Table] t ) k ) ) }
            _ → { ^ ( fail [Ret] co `'package.searchers' must be a table` ) }
        }
        ? ( is_nil s2 ) { break } {}
        : ( Vec Value ) args ( vec_new [Value] )
        ( vec_push [Value] args @ Value { Str ( rc_clone [LStr] name ) } )
        : i at \ ( call_value vm co s2 args 2 )
        : Value loader ( mem_dup ( slot co at ) )
        : Value extra ( mem_dup ( slot co + at 1 ) )
        ? ( is_function loader ) {
            ( vec_clear [Value] args )
            ( vec_push [Value] args @ Value { Str ( rc_clone [LStr] name ) } )
            ( vec_push [Value] args ( mem_dup extra ) )
            : i got \ ( call_value vm co loader args 1 )
            : ~ Value r ( mem_dup ( slot co got ) )
            : Table loaded ( rc_get [Table] . vm loaded )
            ? ! ( is_nil r ) { ( tab_set_str loaded name ( mem_dup r ) ) } {}
            = r ( mem_dup ( tab_get_str loaded name ) )
            ? ( is_nil r ) {
                = r @ Value { Bool T }
                ( tab_set_str loaded name @ Value { Bool T } )
            } {}
            ( push_ret vm r )
            ( push_ret vm extra )
            ^ ( many )
        } {}
        ?? loader {
            Str x → {
                ( string_push_str tried `\n\t` )
                ( string_append tried . ( rc_get [LStr] x ) text )
            }
            _ → {}
        }
        = k + k 1
    }
    : String m ( string_from `module '` )
    ( string_append m . ( rc_get [LStr] name ) text )
    ( string_push_str m `' not found:` )
    ( string_append m tried )
    ^ ( fail_str [Ret] co m )
}

@ __searchpath inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) name \ ( arg_str vm co b n 1 )
    : ( Rc LStr ) path \ ( arg_str vm co b n 2 )
    : ~ String sep ( string_from `.` )
    : ~ String rep ( string_from `/` )
    ? ! ( is_nil ( arg co b n 3 ) ) { : ( Rc LStr ) x \ ( arg_str vm co b n 3 ) = sep ( string_clone . ( rc_get [LStr] x ) text ) } {}
    ? ! ( is_nil ( arg co b n 4 ) ) { : ( Rc LStr ) x \ ( arg_str vm co b n 4 ) = rep ( string_clone . ( rc_get [LStr] x ) text ) } {}
    ?? ( search_path . ( rc_get [LStr] name ) text . ( rc_get [LStr] path ) text sep rep ) {
        T file → { ^ ( str_ret file ) }
        F tried → { ^ ( nil_and vm tried ) }
    }
}

// ── Coroutines ──────────────────────────────────────────────────────

@ __arg_co Vm vm Coroutine co i b i n i k → !( Rc Coroutine ) Value {
    ?? ( arg co b n k ) {
        Co x → { ^ @ !( Rc Coroutine ) Value { T ( rc_clone [Coroutine] x ) } }
        _ → { ^ ( arg_type_error [( Rc Coroutine )] vm co b n k `thread` ) }
    }
}

// Run coroutine t with the n arguments from slot `from` of co. Its
// results, or what it yields, go to Vm.rets.
@ resume inout Vm vm Coroutine co ( Rc Coroutine ) t i from i n → !v Value {
    : Coroutine tc ( rc_get [Coroutine] t )
    ? != ST_SUSPENDED ( co_get tc CO_STATUS ) {
        ^ @ !v Value { F ( str_lit ? == ST_DEAD ( co_get tc CO_STATUS ) `cannot resume dead coroutine` `cannot resume non-suspended coroutine` ) }
    } {}
    ? >= . vm depth MAX_NATIVE { ^ @ !v Value { F ( str_lit `C stack overflow` ) } } {}
    // Hand the arguments over.
    : i at ( co_get tc CO_AT )
    : b fresh < at 0
    : i to ? fresh 1 at
    ( room tc + to n )
    : ~ i k 0
    ~ < k n {
        ( vec_put [Value] . tc st + to k ( mem_dup ( slot co + from k ) ) )
        = k + k 1
    }
    ( co_put co CO_STATUS ST_NORMAL )
    ( co_put tc CO_STATUS ST_RUNNING )
    ( vec_push [( Rc Coroutine )] . vm running ( rc_clone [Coroutine] t ) )
    = . vm depth + . vm depth 1
    : !i Value r ( __resumed vm t fresh n )
    = . vm depth - . vm depth 1
    : ?( Rc Coroutine ) _was ( vec_pop [( Rc Coroutine )] . vm running )
    ( co_put co CO_STATUS ST_RUNNING )
    ?? r {
        T y → {
            : i first ? == y 1 ( co_get tc CO_FROM ) 0
            : i count ? == y 1 ( co_get tc CO_COUNT ) ( co_get tc CO_OPEN )
            ( co_put tc CO_STATUS ? == y 1 ST_SUSPENDED ST_DEAD )
            = k 0
            ~ < k count { ( push_ret vm ( mem_dup ( slot tc + first k ) ) ) = k + k 1 }
            ^ @ !v Value { T 0 }
        }
        F e → {
            ( co_put tc CO_STATUS ST_DEAD )
            ( set_co_error tc ( mem_dup e ) )
            ^ @ !v Value { F e }
        }
    }
}

@ __resumed inout Vm vm ( Rc Coroutine ) t b fresh i n → !i Value {
    : Coroutine tc ( rc_get [Coroutine] t )
    ? fresh { ^ ( call_through vm tc 0 n -1 0 ) } {}
    : i at ( co_get tc CO_AT )
    : i want ( co_get tc CO_WANT )
    ( co_put tc CO_DEPTH - ( co_get tc CO_DEPTH ) 1 )
    ( move_results tc at n at want )
    : i _h \ ( hook_event vm tc HM_RETURN `return` -1 )
    ^ ( run vm tc 0 NEW_FRAME )
}

@ new_coroutine Coroutine co sink Value f → ( Rc Coroutine ) {
    : ( Rc Coroutine ) t ( co_new )
    : Coroutine tc ( rc_get [Coroutine] t )
    ? != 0 ( co_get co CO_HOOKED ) { ( copy_hook tc co ) } {}
    ( vec_push [Value] . tc st f )
    ( co_put tc CO_AT -1 )
    ^ t
}

@ __status_name Coroutine tc → s {
    : i st ( co_get tc CO_STATUS )
    ^ ? == st ST_SUSPENDED `suspended` ? == st ST_RUNNING `running` ? == st ST_NORMAL `normal` `dead`
}

// Close a coroutine that does not run: its pending variables are closed,
// and the error that stopped it, or one that closing raised, is given.
@ close_coroutine inout Vm vm ( Rc Coroutine ) t sink Value err → !Value Value {
    : Coroutine tc ( rc_get [Coroutine] t )
    ( co_put tc CO_DEPTH 0 )
    ( co_put tc CO_STATUS ST_DEAD )
    ? == 0 ( vec_len [i] . tc tbc ) { ^ @ !Value Value { T err } } {}
    ? >= . vm depth MAX_NATIVE { ^ @ !Value Value { F ( str_lit `C stack overflow` ) } } {}
    // As a failed protected call whose slot is below every variable.
    ( room tc 4 )
    : ~ Value cur err
    ( vec_push [( Rc Coroutine )] . vm running ( rc_clone [Coroutine] t ) )
    = . vm depth + . vm depth 1
    ( co_put tc CO_NNY 1 )
    ( co_put tc CO_STATUS ST_RUNNING )
    ~ > ( vec_len [i] . tc tbc ) 0 {
        : i at ( vec_at [i] . tc tbc - ( vec_len [i] . tc tbc ) 1 )
        ( vec_truncate [i] . tc tbc - ( vec_len [i] . tc tbc ) 1 )
        ( co_put tc CO_DEPTH 0 )
        ?? ( close_one vm tc at ( mem_dup cur ) ) {
            T _x → {}
            F e → { = cur e = . vm handled F }
        }
    }
    ( co_put tc CO_NNY 0 )
    ( co_put tc CO_STATUS ST_DEAD )
    = . vm depth - . vm depth 1
    : ?( Rc Coroutine ) _was ( vec_pop [( Rc Coroutine )] . vm running )
    ^ @ !Value Value { T cur }
}

@ __co_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        CoCreate → {
            : Value f \ ( arg_fun vm co b n 1 )
            ^ ( one @ Value { Co ( new_coroutine co f ) } )
        }
        CoResume → {
            : ( Rc Coroutine ) t \ ( __arg_co vm co b n 1 )
            ?? ( resume vm co t + b 1 - n 1 ) {
                T _x → {
                    : b _ok ( vec_insert [Value] . vm rets 0 @ Value { Bool T } )
                    ^ ( many )
                }
                F e → {
                    ( vec_clear [Value] . vm rets )
                    = . vm handled F
                    ( push_ret vm @ Value { Bool F } )
                    ( push_ret vm e )
                    ^ ( many )
                }
            }
        }
        CoWrap → {
            : Value f \ ( arg_fun vm co b n 1 )
            : ( Vec Value ) ups ( vec_new [Value] )
            ( vec_push [Value] ups @ Value { Co ( new_coroutine co f ) } )
            ^ ( one @ Value { NatC ( rc_new [NatClosure] @ NatClosure { @ Fn { CoWrapCall } ups } ) } )
        }
        CoWrapCall → {
            ?? ( upvalue co b 0 ) {
                Co t0 → {
                    : ( Rc Coroutine ) t ( rc_clone [Coroutine] t0 )
                    ?? ( resume vm co t b n ) {
                        T _x → { ^ ( many ) }
                        F e → { ^ ( __wrap_failed vm co t e ) }
                    }
                }
                _ → { ^ ( none ) }
            }
        }
        CoStatus → {
            : ( Rc Coroutine ) t \ ( __arg_co vm co b n 1 )
            ^ ( str_ret ( string_from ( __status_name ( rc_get [Coroutine] t ) ) ) )
        }
        CoRunning → {
            ( push_ret vm @ Value { Co ( rc_clone [Coroutine] ( vec_at [( Rc Coroutine )] . vm running - ( vec_len [( Rc Coroutine )] . vm running ) 1 ) ) } )
            ( push_ret vm @ Value { Bool == 1 ( vec_len [( Rc Coroutine )] . vm running ) } )
            ^ ( many )
        }
        CoIsYieldable → {
            ? > n 0 {
                : ( Rc Coroutine ) t \ ( __arg_co vm co b n 1 )
                ^ ( yes_no == 0 ( co_get ( rc_get [Coroutine] t ) CO_NNY ) )
            } {}
            ^ ( yes_no == 0 ( co_get co CO_NNY ) )
        }
        CoClose → {
            : ( Rc Coroutine ) t \ ( __arg_co vm co b n 1 )
            : Coroutine tc ( rc_get [Coroutine] t )
            : i st ( co_get tc CO_STATUS )
            ? | == st ST_RUNNING == st ST_NORMAL {
                : String m ( string_from `cannot close a ` )
                ( string_push_str m ( __status_name tc ) )
                ( string_push_str m ` coroutine` )
                ^ ( fail_str [Ret] co m )
            } {}
            : Value err ( mem_dup ( co_error tc ) )
            ( set_co_error tc @ Value { Nil } )
            : Value r \ ( close_coroutine vm t err )
            ? ( is_nil r ) { ^ ( yes_no T ) } {}
            ( push_ret vm @ Value { Bool F } )
            ( push_ret vm r )
            ^ ( many )
        }
        _ → { ^ ( none ) }
    }
}

// An error out of a wrapped coroutine: its variables are closed, and a
// message says where the call was.
@ __wrap_failed inout Vm vm Coroutine co ( Rc Coroutine ) t sink Value err → !Ret Value {
    : Coroutine tc ( rc_get [Coroutine] t )
    : ~ Value e err
    ? == ST_DEAD ( co_get tc CO_STATUS ) {
        = . vm handled F
        ?? ( close_coroutine vm t ( mem_dup e ) ) { T x → { = e x } F x → { = e x } }
    } {}
    ?? e {
        Str x → {
            : String o ( where co 1 )
            ( string_append o . ( rc_get [LStr] x ) text )
            ^ @ !Ret Value { F ( str_of o ) }
        }
        _ → {}
    }
    ^ @ !Ret Value { F e }
}

// Upvalue k of the running library function.
@ upvalue Coroutine co i b i k → Value {
    ?? ( slot co - b 1 ) {
        NatC c → { ^ ( vec_at [Value] . ( rc_get [NatClosure] c ) ups k ) }
        _ → { ^ @ Value { Nil } }
    }
}

// ── Which function ──────────────────────────────────────────────────

@ native inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    : i id # i fn
    ? < id # i @ Fn { CoCreate } { ^ ( __base vm co fn b n ) } {}
    ? < id # i @ Fn { StrByte } { ^ ( __co_lib vm co fn b n ) } {}
    ? < id # i @ Fn { TabConcat } { ^ ( string_lib vm co fn b n ) } {}
    ? < id # i @ Fn { MathAbs } { ^ ( table_lib vm co fn b n ) } {}
    ? < id # i @ Fn { Utf8Char } { ^ ( math_lib vm co fn b n ) } {}
    ? < id # i @ Fn { OsClock } { ^ ( utf8_lib vm co fn b n ) } {}
    ? < id # i @ Fn { DbgTraceback } { ^ ( os_lib vm co fn b n ) } {}
    ^ ( debug_lib vm co fn b n )
}
