// embed.nu — Lua inside a NURL program, as README.md shows it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `../src/value.nu`
$ `../src/lua.nu`

@ main → i {
    : ~ Lua l ( lua_new F )
    ( lua_set_global l `limit` @ Value { Int 4 } )
    : String src ( string_from `local t = {} for i = 1, limit do t[i] = i * i end return table.concat(t, ' '), #t` )
    ?? ( lua_run l src ( string_from `=squares` ) ) {
        F e → { ( nurl_eprintln ( string_data e ) ) ^ 1 }
        T results → {
            ~ v results {
                ?? ( lua_text l v ) { T t → { ( nurl_print ( string_data t ) ) ( nurl_print `\n` ) } F _e → {} }
            }
        }
    }
    // An error comes back as text, and the state goes on.
    ?? ( lua_run l ( string_from `error('no')` ) ( string_from `=bad` ) ) {
        F e → { ( nurl_print ( string_data e ) ) ( nurl_print `\n` ) }
        T _r → { ^ 1 }
    }
    ?? ( lua_run l ( string_from `function twice(x) return 2 * x end` ) ( string_from `=more` ) ) { T _r → {} F _e → { ^ 1 } }
    : ( Vec Value ) args ( vec_new [Value] )
    ( vec_push [Value] args @ Value { Num 1.5 } )
    : Value f ( lua_get_global l `twice` )
    ?? ( lua_call l f args ) {
        F _e → { ^ 1 }
        T rs → { ?? ( vec_at [Value] rs 0 ) { Num x → { ^ ? == x 3.0 0 1 } _ → { ^ 1 } } }
    }
}
