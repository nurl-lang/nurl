// main.nu — the `lua` command.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `lua.nu`

@ main → i {
    : ~ Lua l ( lua_new )
    ? < ( nurl_argv_count ) 2 {
        ( nurl_eprintln `usage: lua script [args]` )
        ^ 1
    } {}
    : String path ( string_from ( nurl_argv_get 1 ) )
    : ( Rc Table ) argt ( tab_new 0 0 )
    : Table at ( rc_get [Table] argt )
    : ( Vec Value ) args ( vec_new [Value] )
    : ~ i k 0
    ~ < k ( nurl_argv_count ) {
        : String a ( string_from ( nurl_argv_get k ) )
        ? > k 1 { ( vec_push [Value] args ( str_of ( string_clone a ) ) ) } {}
        ( tab_set at @ Value { Int - k 1 } ( str_of a ) )
        = k + k 1
    }
    ( tab_set ( rc_get [Table] . . l vm globals ) ( str_lit `arg` ) @ Value { Tab argt } )
    : Value env ( globals_value . l vm )
    ?? ( load_file . l vm path ( string_from `bt` ) env ) {
        F e → { ^ ( __report e ) }
        T f → {
            ?? ( lua_call l f args ) {
                F e → {
                    ( lua_close l )
                    ^ ( __report e )
                }
                T _x → { ( lua_close l ) ^ 0 }
            }
        }
    }
}

@ __report String e → i {
    ( flush )
    ( nurl_eprint `lua: ` )
    ( nurl_eprintln ( string_data e ) )
    ^ 1
}
