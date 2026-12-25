// main.nu — the `lua` command.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/core/option.nu`
$ `stdlib/std/term.nu`
$ `stdlib/ext/env.nu`
$ `value.nu`
$ `vm.nu`
$ `lib.nu`
$ `lua.nu`

// What the command line asks for.
: Options {
    b interactive
    b version
    b execute
    b noenv
    // The place of the script among the arguments; 0 when there is none.
    i script
}

@ main → i {
    : ( Vec String ) argv ( vec_new [String] )
    : ~ i k 0
    ~ < k ( nurl_argv_count ) {
        ( vec_push [String] argv ( string_from ( nurl_argv_get k ) ) )
        = k + k 1
    }
    : ~ String prog ( string_from `lua` )
    ? & > ( vec_len [String] argv ) 0 > ( string_len ( vec_at [String] argv 0 ) ) 0 { = prog ( string_clone ( vec_at [String] argv 0 ) ) } {}
    ?? ( __options argv ) {
        F bad → { ( __usage prog ( vec_at [String] argv bad ) ) ^ 1 }
        T o → {
            ? . o version { ( __version ) } {}
            : ~ Lua l ( lua_new . o noenv )
            : b ok ( __run l argv o prog )
            ( lua_close l )
            ^ ? ok 0 1
        }
    }
}

@ __part String t i from i to → String { ^ ( string_from_slice ( string_bytes t ) from - to from ) }

@ __version → v { ( nurl_print `Lua 5.4 on NURL. The language is by Lua.org, PUC-Rio\n` ) }

// The options before the script, or the place of a wrong one.
@ __options ( Vec String ) argv → !Options i {
    : ~ Options o @ Options { F F F F 0 }
    : i n ( vec_len [String] argv )
    : ~ i k 1
    ~ < k n {
        : String a ( vec_at [String] argv k )
        ? != 45 ( string_get a 0 ) { = . o script k ^ @ !Options i { T o } } {}
        : i c ( string_get a 1 )
        : i len ( string_len a )
        ? == len 1 { = . o script k ^ @ !Options i { T o } } {}
        ? | == c 101 == c 108 {
            // -e and -l take the rest, or the next argument.
            ? == c 101 { = . o execute T } {}
            ? == len 2 {
                ? >= + k 1 n { ^ @ !Options i { F k } } {}
                ? == 45 ( string_get ( vec_at [String] argv + k 1 ) 0 ) { ^ @ !Options i { F k } } {}
                = k + k 1
            } {}
        } {
            ? > len 2 { ^ @ !Options i { F k } } {}
            ? == c 45 {
                = . o script ? < + k 1 n + k 1 0
                ^ @ !Options i { T o }
            } {}
            ? == c 69 { = . o noenv T } {
                ? | == c 105 == c 118 {
                    = . o version T
                    ? == c 105 { = . o interactive T } {}
                } { ? != c 87 { ^ @ !Options i { F k } } {} }
            }
        }
        = k + k 1
    }
    ^ @ !Options i { T o }
}

@ __usage String prog String bad → v {
    : String m ( string_clone prog )
    ( string_push_str m `: ` )
    : i c ( string_get bad 1 )
    ? & == 2 ( string_len bad ) | == c 101 == c 108 {
        ( string_push_str m `'` )
        ( string_append m bad )
        ( string_push_str m `' needs argument\n` )
    } {
        ( string_push_str m `unrecognized option '` )
        ( string_append m bad )
        ( string_push_str m `'\n` )
    }
    ( string_push_str m `usage: ` )
    ( string_append m prog )
    ( string_push_str m ` [options] [script [args]]
Available options are:
  -e stat   execute string 'stat'
  -i        enter interactive mode after executing 'script'
  -l mod    require library 'mod' into global 'mod'
  -l g=mod  require library 'mod' into global 'g'
  -v        show version information
  -E        ignore environment variables
  -W        turn warnings on
  --        stop handling options
  -         stop handling options and execute stdin
` )
    ( nurl_eprint ( string_data m ) )
}

@ __report String prog String e → b {
    ( flush )
    ? > ( string_len prog ) 0 {
        ( nurl_eprint ( string_data prog ) )
        ( nurl_eprint `: ` )
    } {}
    ( nurl_eprintln ( string_data e ) )
    ^ F
}

// T when a call went well; else its error is printed.
@ __went String prog ! ( Vec Value ) String r → b {
    ?? r {
        T _x → { ^ T }
        F e → { ^ ( __report prog e ) }
    }
}

@ __run inout Lua l ( Vec String ) argv Options o String prog → b {
    ( lua_catch_interrupt l )
    ( __set_arg l argv . o script )
    ? & ! . o noenv ! ( __init l prog ) { ^ F } {}
    : i end ? > . o script 0 . o script ( vec_len [String] argv )
    : ~ i k 1
    ~ < k end {
        : String a ( vec_at [String] argv k )
        : i c ( string_get a 1 )
        ? | == c 101 == c 108 {
            : ~ String text ( __part a 2 ( string_len a ) )
            ? == 0 ( string_len text ) { = k + k 1 = text ( string_clone ( vec_at [String] argv k ) ) } {}
            : b ok ? == c 101 ( __went prog ( lua_run l text ( string_from `=(command line)` ) ) ) ( __library l text prog )
            ? ! ok { ^ F } {}
        } {}
        ? == c 87 { ( lua_warnings l T ) } {}
        = k + k 1
    }
    ? > . o script 0 {
        ? ! ( __script l argv . o script prog ) { ^ F } {}
    } {}
    ? . o interactive { ( __interact l prog ) ^ T } {}
    ? | > . o script 0 | . o execute . o version { ^ T } {}
    ? ( term_is_tty 0 ) {
        ( __version )
        ( __interact l prog )
        ^ T
    } {}
    ^ ( __file l ( string_new ) ( vec_new [Value] ) prog )
}

// The global `arg`: the script is at 0, what is before it below.
@ __set_arg inout Lua l ( Vec String ) argv i script → v {
    : ( Rc Table ) t ( tab_new 0 0 )
    : ~ i k 0
    ~ a argv {
        ( tab_set ( rc_get [Table] t ) @ Value { Int - k script } ( str_of ( string_clone a ) ) )
        = k + k 1
    }
    ( lua_set_global l `arg` @ Value { Tab t } )
}

// LUA_INIT_5_4, or LUA_INIT: a chunk, or `@` and a file.
@ __init inout Lua l String prog → b {
    : ~ s name `=LUA_INIT_5_4`
    : ~ ? String v ( env_get `LUA_INIT_5_4` )
    ? ! ( opt_is_some [String] v ) { = name `=LUA_INIT` = v ( env_get `LUA_INIT` ) } {}
    ?? v {
        F → { ^ T }
        T t → {
            ? == 64 ( string_get t 0 ) { ^ ( __file l ( __part t 1 ( string_len t ) ) ( vec_new [Value] ) prog ) } {}
            ^ ( __went prog ( lua_run l t ( string_from name ) ) )
        }
    }
}

@ __file inout Lua l String path sink ( Vec Value ) args String prog → b {
    ?? ( lua_load_file l path ) {
        F e → { ^ ( __report prog e ) }
        T f → { ^ ( __went prog ( lua_call l f args ) ) }
    }
}

// The script, with the values of `arg` from 1 on.
@ __script inout Lua l ( Vec String ) argv i at String prog → b {
    : String name ( vec_at [String] argv at )
    : b dash & == 1 ( string_len name ) == 45 ( string_get name 0 )
    : b literal != 0 ( nurl_str_eq ( string_data ( vec_at [String] argv - at 1 ) ) `--` )
    : String path ? & dash ! literal ( string_new ) ( string_clone name )
    ?? ( lua_load_file l path ) {
        F e → { ^ ( __report prog e ) }
        T f → {
            : ( Vec Value ) args ( vec_new [Value] )
            : Value given ( lua_get_global l `arg` )
            ?? given {
                Tab t → {
                    : Table at2 ( rc_get [Table] t )
                    : i n ( tab_len at2 )
                    : ~ i k 1
                    ~ <= k n {
                        ( vec_push [Value] args ( mem_dup ( tab_get_int at2 k ) ) )
                        = k + k 1
                    }
                }
                _ → { ^ ( __report prog ( string_from `'arg' is not a table` ) ) }
            }
            ^ ( __went prog ( lua_call l f args ) )
        }
    }
}

// -l: `mod`, `global=mod`, or `mod-version`, whose global is `mod`.
@ __library inout Lua l String text String prog → b {
    : ~ i eq ( nurl_str_find ( string_data text ) `=` )
    : ~ String global ( string_clone text )
    : ~ String module ( string_clone text )
    ? >= eq 0 {
        = global ( __part text 0 eq )
        = module ( __part text + eq 1 ( string_len text ) )
    } {
        : i dash ( nurl_str_find ( string_data text ) `-` )
        ? >= dash 0 { = global ( __part text 0 dash ) } {}
    }
    : Value f ( lua_get_global l `require` )
    : ( Vec Value ) args ( vec_new [Value] )
    ( vec_push [Value] args ( str_of module ) )
    ?? ( lua_call l f args ) {
        F e → { ^ ( __report prog e ) }
        T rs → {
            ( lua_set_global l ( string_data global ) ? > ( vec_len [Value] rs ) 0 ( mem_dup ( vec_at [Value] rs 0 ) ) @ Value { Nil } )
            ^ T
        }
    }
}

// ── The interactive mode ────────────────────────────────────────────

// A line, after the prompt that the global `name` gives.
@ __ask inout Lua l s name s default → ?String {
    : Value p ( lua_get_global l name )
    ? ( is_nil p ) { ( nurl_print default ) } {
        ?? ( lua_text l p ) { T t → { ( write_string t ) } F _e → {} }
    }
    ( flush )
    ^ ( lua_stdin_line l )
}

// A chunk from the lines typed: an expression, or a statement on as many
// lines as it takes.
@ __typed inout Lua l String first → !Value String {
    : String name ( string_from `=stdin` )
    : String e ( string_from `return ` )
    ( string_append e first )
    ( string_push_char e 59 )
    ?? ( lua_compile l e name ) { T f → { ^ @ !Value String { T f } } F _m → {} }
    : String text ( string_clone first )
    ~ T {
        ?? ( lua_compile l text name ) {
            T f → { ^ @ !Value String { T f } }
            F m → {
                ? ! ( string_ends_with m `<eof>` ) { ^ @ !Value String { F m } } {}
                ?? ( __ask l `_PROMPT2` `>> ` ) {
                    F → { ^ @ !Value String { F m } }
                    T more → {
                        ( string_push_char text 10 )
                        ( string_append text more )
                    }
                }
            }
        }
    }
}

@ __interact inout Lua l String prog → v {
    : String quiet ( string_new )
    ~ T {
        ?? ( __ask l `_PROMPT` `> ` ) {
            F → { ( nurl_print `\n` ) ^ }
            T line → {
                : ~ String text line
                // `=e` is short for `return e`.
                ? == 61 ( string_get text 0 ) {
                    : String e ( string_from `return ` )
                    ( string_push_window e ( string_bytes text ) 1 - ( string_len text ) 1 )
                    = text e
                } {}
                ?? ( __typed l text ) {
                    F m → { : b _f ( __report quiet m ) }
                    T f → {
                        ?? ( lua_call l f ( vec_new [Value] ) ) {
                            F m → { : b _f ( __report quiet m ) }
                            T rs → { ? > ( vec_len [Value] rs ) 0 { ( __show l rs prog ) } {} }
                        }
                    }
                }
            }
        }
    }
}

@ __show inout Lua l sink ( Vec Value ) rs String prog → v {
    : Value f ( lua_get_global l `print` )
    ?? ( lua_call_plain l f rs ) {
        T _x → {}
        F e → {
            : String m ( string_from `error calling 'print' (` )
            ( string_append m e )
            ( string_push_char m 41 )
            : b _f ( __report prog m )
        }
    }
}
