// lua.nu — a Lua 5.4 state: make one, load a chunk, call it.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`
$ `vm.nu`
$ `lib.nu`

: Lua {
    Vm vm
    ( Rc Coroutine ) main
}

@ __lib Vm vm s name → ( Rc Table ) {
    : ( Rc Table ) t ( tab_new 0 32 )
    ( tab_set ( rc_get [Table] . vm globals ) ( str_lit name ) @ Value { Tab ( rc_clone [Table] t ) } )
    ( tab_set ( rc_get [Table] . vm loaded ) ( str_lit name ) @ Value { Tab ( rc_clone [Table] t ) } )
    ^ t
}

@ __reg ( Rc Table ) t s name Fn fn → v { ( tab_set ( rc_get [Table] t ) ( str_lit name ) @ Value { Nat fn } ) }

@ __event_names → ( Vec ( Rc LStr ) ) {
    : ( Vec ( Rc LStr ) ) out ( vec_new [( Rc LStr )] )
    : [s names [s |
    `__add` `__sub` `__mul` `__mod` `__pow` `__div` `__idiv` `__band` `__bor` `__bxor` `__shl` `__shr` `__unm` `__bnot`
    `__index` `__newindex` `__call` `__concat` `__len` `__eq` `__lt` `__le` `__close` `__gc` `__mode` `__name`
    `__tostring` `__pairs` `__metatable`
    ]
    ~ x names { ( vec_push [( Rc LStr )] out ( lstr_new ( string_from x ) ) ) }
    ^ out
}

@ lua_new → Lua {
    : ( Vec ? ( Rc Table ) ) metas ( vec_new [? ( Rc Table )] )
    : ~ i k 0
    ~ < k 8 { ( vec_push [? ( Rc Table )] metas @ ?( Rc Table ) { F } ) = k + k 1 }
    : ( Rc Coroutine ) main ( co_new )
    ( co_put ( rc_get [Coroutine] main ) CO_STATUS ST_RUNNING )
    ( co_put ( rc_get [Coroutine] main ) CO_NNY 1 )
    : ( Vec ( Rc Coroutine ) ) running ( vec_new [( Rc Coroutine )] )
    ( vec_push [( Rc Coroutine )] running ( rc_clone [Coroutine] main ) )
    : ( Vec i ) seed ( vec_new [i] )
    ( seed_random seed ( monotonic_ns ) ( now_ms ) )
    : ~ Vm vm @ Vm {
        ( tab_new 0 64 ) ( tab_new 0 16 ) ( tab_new 0 0 ) ( __event_names ) metas ( vec_new [Value] ) running 0
        @ Value { Nil } F 0 ( monotonic_ns ) seed ( vec_zeroed [i] VO_FIELDS ) ( vec_new [( Rc OpenFile )] ) ( vec_new [( Weak LuaFile )] )
        @ Value { Nil } @ Value { Nil } ( vec_new [( Rc Table )] )
    }
    ( __open_libs vm )
    ^ @ Lua { vm main }
}

@ __open_libs inout Vm vm → v {
    : ( Rc Table ) g ( rc_clone [Table] . vm globals )
    ( tab_set ( rc_get [Table] g ) ( str_lit `_G` ) @ Value { Tab ( rc_clone [Table] g ) } )
    ( tab_set ( rc_get [Table] . vm loaded ) ( str_lit `_G` ) @ Value { Tab ( rc_clone [Table] g ) } )
    ( tab_set ( rc_get [Table] g ) ( str_lit `_VERSION` ) ( str_lit `Lua 5.4` ) )
    ( __reg g `assert` @ Fn { Assert } )
    ( __reg g `collectgarbage` @ Fn { CollectGarbage } )
    ( __reg g `dofile` @ Fn { DoFile } )
    ( __reg g `error` @ Fn { Error } )
    ( __reg g `getmetatable` @ Fn { GetMeta } )
    ( __reg g `ipairs` @ Fn { IPairs } )
    ( __reg g `load` @ Fn { Load } )
    ( __reg g `loadfile` @ Fn { LoadFile } )
    ( __reg g `next` @ Fn { Next } )
    ( __reg g `pairs` @ Fn { Pairs } )
    ( __reg g `pcall` @ Fn { PCall } )
    ( __reg g `print` @ Fn { Print } )
    ( __reg g `rawequal` @ Fn { RawEqual } )
    ( __reg g `rawget` @ Fn { RawGet } )
    ( __reg g `rawlen` @ Fn { RawLen } )
    ( __reg g `rawset` @ Fn { RawSet } )
    ( __reg g `require` @ Fn { Require } )
    ( __reg g `select` @ Fn { Select } )
    ( __reg g `setmetatable` @ Fn { SetMeta } )
    ( __reg g `tonumber` @ Fn { ToNumber } )
    ( __reg g `tostring` @ Fn { ToString } )
    ( __reg g `type` @ Fn { Type } )
    ( __reg g `warn` @ Fn { Warn } )
    ( __reg g `xpcall` @ Fn { XPCall } )

    : ( Rc Table ) c ( __lib vm `coroutine` )
    ( __reg c `close` @ Fn { CoClose } )
    ( __reg c `create` @ Fn { CoCreate } )
    ( __reg c `isyieldable` @ Fn { CoIsYieldable } )
    ( __reg c `resume` @ Fn { CoResume } )
    ( __reg c `running` @ Fn { CoRunning } )
    ( __reg c `status` @ Fn { CoStatus } )
    ( __reg c `wrap` @ Fn { CoWrap } )
    ( __reg c `yield` @ Fn { CoYield } )

    : ( Rc Table ) x ( __lib vm `string` )
    ( __reg x `byte` @ Fn { StrByte } )
    ( __reg x `char` @ Fn { StrChar } )
    ( __reg x `dump` @ Fn { StrDump } )
    ( __reg x `find` @ Fn { StrFind } )
    ( __reg x `format` @ Fn { StrFormat } )
    ( __reg x `gmatch` @ Fn { StrGmatch } )
    ( __reg x `gsub` @ Fn { StrGsub } )
    ( __reg x `len` @ Fn { StrLen } )
    ( __reg x `lower` @ Fn { StrLower } )
    ( __reg x `match` @ Fn { StrMatch } )
    ( __reg x `pack` @ Fn { StrPack } )
    ( __reg x `packsize` @ Fn { StrPackSize } )
    ( __reg x `rep` @ Fn { StrRep } )
    ( __reg x `reverse` @ Fn { StrReverse } )
    ( __reg x `sub` @ Fn { StrSub } )
    ( __reg x `unpack` @ Fn { StrUnpack } )
    ( __reg x `upper` @ Fn { StrUpper } )
    : ( Rc Table ) sm ( tab_new 0 1 )
    ( tab_set ( rc_get [Table] sm ) ( str_lit `__index` ) @ Value { Tab ( rc_clone [Table] x ) } )
    ( vec_put [? ( Rc Table )] . vm metas T_STR @ ?( Rc Table ) { T sm } )

    : ( Rc Table ) t ( __lib vm `table` )
    ( __reg t `concat` @ Fn { TabConcat } )
    ( __reg t `insert` @ Fn { TabInsert } )
    ( __reg t `move` @ Fn { TabMove } )
    ( __reg t `pack` @ Fn { TabPack } )
    ( __reg t `remove` @ Fn { TabRemove } )
    ( __reg t `sort` @ Fn { TabSort } )
    ( __reg t `unpack` @ Fn { TabUnpack } )

    : ( Rc Table ) m ( __lib vm `math` )
    ( __reg m `abs` @ Fn { MathAbs } )
    ( __reg m `acos` @ Fn { MathAcos } )
    ( __reg m `asin` @ Fn { MathAsin } )
    ( __reg m `atan` @ Fn { MathAtan } )
    ( __reg m `ceil` @ Fn { MathCeil } )
    ( __reg m `cos` @ Fn { MathCos } )
    ( __reg m `deg` @ Fn { MathDeg } )
    ( __reg m `exp` @ Fn { MathExp } )
    ( __reg m `floor` @ Fn { MathFloor } )
    ( __reg m `fmod` @ Fn { MathFmod } )
    ( __reg m `log` @ Fn { MathLog } )
    ( __reg m `max` @ Fn { MathMax } )
    ( __reg m `min` @ Fn { MathMin } )
    ( __reg m `modf` @ Fn { MathModf } )
    ( __reg m `rad` @ Fn { MathRad } )
    ( __reg m `random` @ Fn { MathRandom } )
    ( __reg m `randomseed` @ Fn { MathRandomSeed } )
    ( __reg m `sin` @ Fn { MathSin } )
    ( __reg m `sqrt` @ Fn { MathSqrt } )
    ( __reg m `tan` @ Fn { MathTan } )
    ( __reg m `tointeger` @ Fn { MathToInteger } )
    ( __reg m `type` @ Fn { MathType } )
    ( __reg m `ult` @ Fn { MathUlt } )
    : Table mt ( rc_get [Table] m )
    ( tab_set mt ( str_lit `pi` ) @ Value { Num 3.141592653589793 } )
    ( tab_set mt ( str_lit `huge` ) @ Value { Num ( float_inf ) } )
    ( tab_set mt ( str_lit `maxinteger` ) @ Value { Int 0x7FFFFFFFFFFFFFFF } )
    ( tab_set mt ( str_lit `mininteger` ) @ Value { Int << 1 63 } )

    : ( Rc Table ) u8 ( __lib vm `utf8` )
    ( __reg u8 `char` @ Fn { Utf8Char } )
    ( __reg u8 `codepoint` @ Fn { Utf8Codepoint } )
    ( __reg u8 `codes` @ Fn { Utf8Codes } )
    ( __reg u8 `len` @ Fn { Utf8Len } )
    ( __reg u8 `offset` @ Fn { Utf8Offset } )
    : String cp ( string_from `[` )
    ( string_push_char cp 0 )
    ( string_push_str cp `-` )
    ( string_push_char cp 0x7F )
    ( string_push_char cp 0xC2 )
    ( string_push_str cp `-` )
    ( string_push_char cp 0xFD )
    ( string_push_str cp `][` )
    ( string_push_char cp 0x80 )
    ( string_push_str cp `-` )
    ( string_push_char cp 0xBF )
    ( string_push_str cp `]*` )
    ( tab_set ( rc_get [Table] u8 ) ( str_lit `charpattern` ) ( str_of cp ) )

    : ( Rc Table ) o ( __lib vm `os` )
    ( __reg o `clock` @ Fn { OsClock } )
    ( __reg o `date` @ Fn { OsDate } )
    ( __reg o `difftime` @ Fn { OsDifftime } )
    ( __reg o `execute` @ Fn { OsExecute } )
    ( __reg o `exit` @ Fn { OsExit } )
    ( __reg o `getenv` @ Fn { OsGetenv } )
    ( __reg o `remove` @ Fn { OsRemove } )
    ( __reg o `rename` @ Fn { OsRename } )
    ( __reg o `setlocale` @ Fn { OsSetlocale } )
    ( __reg o `time` @ Fn { OsTime } )
    ( __reg o `tmpname` @ Fn { OsTmpname } )

    : ( Rc Table ) io ( __lib vm `io` )
    ( __reg io `close` @ Fn { IoClose } )
    ( __reg io `flush` @ Fn { IoFlush } )
    ( __reg io `input` @ Fn { IoInput } )
    ( __reg io `lines` @ Fn { IoLines } )
    ( __reg io `open` @ Fn { IoOpen } )
    ( __reg io `output` @ Fn { IoOutput } )
    ( __reg io `popen` @ Fn { IoPopen } )
    ( __reg io `read` @ Fn { IoRead } )
    ( __reg io `tmpfile` @ Fn { IoTmpfile } )
    ( __reg io `type` @ Fn { IoType } )
    ( __reg io `write` @ Fn { IoWrite } )

    : ( Rc Table ) fm ( tab_new 0 8 )
    : ( Rc Table ) fi ( tab_new 0 8 )
    ( __reg fi `close` @ Fn { FileClose } )
    ( __reg fi `flush` @ Fn { FileFlush } )
    ( __reg fi `lines` @ Fn { FileLines } )
    ( __reg fi `read` @ Fn { FileRead } )
    ( __reg fi `seek` @ Fn { FileSeek } )
    ( __reg fi `setvbuf` @ Fn { FileSetvbuf } )
    ( __reg fi `write` @ Fn { FileWrite } )
    ( tab_set ( rc_get [Table] fm ) ( str_lit `__index` ) @ Value { Tab fi } )
    ( tab_set ( rc_get [Table] fm ) ( str_lit `__name` ) ( str_lit `FILE*` ) )
    ( __reg fm `__gc` @ Fn { FileCloseVar } )
    ( __reg fm `__close` @ Fn { FileCloseVar } )
    ( __reg fm `__tostring` @ Fn { FileToString } )
    ( vec_put [? ( Rc Table )] . vm metas T_FILE @ ?( Rc Table ) { T fm } )
    : Value in ( new_file vm ( of_std FK_STDIN ) )
    : Value out ( new_file vm ( of_std FK_STDOUT ) )
    : Value err ( new_file vm ( of_std FK_STDERR ) )
    = . vm input ( mem_dup in )
    = . vm output ( mem_dup out )
    ( tab_set ( rc_get [Table] io ) ( str_lit `stdin` ) in )
    ( tab_set ( rc_get [Table] io ) ( str_lit `stdout` ) out )
    ( tab_set ( rc_get [Table] io ) ( str_lit `stderr` ) err )

    : ( Rc Table ) d ( __lib vm `debug` )
    ( __reg d `getinfo` @ Fn { DbgGetinfo } )
    ( __reg d `getlocal` @ Fn { DbgGetlocal } )
    ( __reg d `getmetatable` @ Fn { DbgGetmetatable } )
    ( __reg d `getregistry` @ Fn { DbgGetregistry } )
    ( __reg d `getupvalue` @ Fn { DbgGetupvalue } )
    ( __reg d `getuservalue` @ Fn { DbgGetuservalue } )
    ( __reg d `sethook` @ Fn { DbgSethook } )
    ( __reg d `gethook` @ Fn { DbgGethook } )
    ( __reg d `setlocal` @ Fn { DbgSetlocal } )
    ( __reg d `setmetatable` @ Fn { DbgSetmetatable } )
    ( __reg d `setupvalue` @ Fn { DbgSetupvalue } )
    ( __reg d `setuservalue` @ Fn { DbgSetuservalue } )
    ( __reg d `traceback` @ Fn { DbgTraceback } )
    ( __reg d `upvalueid` @ Fn { DbgUpvalueid } )
    ( __reg d `upvaluejoin` @ Fn { DbgUpvaluejoin } )

    // Where the reference implementation keeps the hooks of coroutines.
    : ( Rc Table ) hk ( tab_new 0 0 )
    : ( Rc Table ) hkm ( tab_new 0 1 )
    ( tab_set ( rc_get [Table] hkm ) ( str_lit `__mode` ) ( str_lit `k` ) )
    ( tab_set_meta hk @ ?( Rc Table ) { T hkm } )
    ( tab_set ( rc_get [Table] . vm registry ) ( str_lit `_HOOKKEY` ) @ Value { Tab hk } )

    : ( Rc Table ) p ( __lib vm `package` )
    ( tab_set ( rc_get [Table] p ) ( str_lit `loaded` ) @ Value { Tab ( rc_clone [Table] . vm loaded ) } )
    ( tab_set ( rc_get [Table] p ) ( str_lit `preload` ) @ Value { Tab ( tab_new 0 0 ) } )
    ( tab_set ( rc_get [Table] p ) ( str_lit `path` ) ( str_lit `./?.lua;./?/init.lua` ) )
    : ( Rc Table ) sr ( tab_new 2 0 )
    ( tab_set_int ( rc_get [Table] sr ) 1 @ Value { Nat @ Fn { SearchPreload } } )
    ( tab_set_int ( rc_get [Table] sr ) 2 @ Value { Nat @ Fn { SearchLua } } )
    ( tab_set_int ( rc_get [Table] sr ) 3 @ Value { Nat @ Fn { SearchC } } )
    ( tab_set_int ( rc_get [Table] sr ) 4 @ Value { Nat @ Fn { SearchRoot } } )
    ( tab_set ( rc_get [Table] p ) ( str_lit `searchers` ) @ Value { Tab sr } )
    ( __reg p `searchpath` @ Fn { SearchPath } )
    ( __reg p `loadlib` @ Fn { LoadLib } )
    ( tab_set ( rc_get [Table] p ) ( str_lit `cpath` ) ( str_lit `./?.so` ) )
    ( tab_set ( rc_get [Table] p ) ( str_lit `config` ) ( str_lit `/\n;\n?\n!\n-\n` ) )
}

// Run a chunk of source text: its error as text, if it has one.
@ lua_run inout Lua l String src String name → !v String {
    : Value env ( globals_value . l vm )
    : Value f \ ( compile . l vm ( string_clone src ) name env )
    : ( Vec Value ) args ( vec_new [Value] )
    ( vec_push [Value] args @ Value { Nil } )
    ^ ( lua_call l f args )
}

// Call a function; an error comes back as text, with a traceback.
@ lua_call inout Lua l Value f ( Vec Value ) args → !v String {
    : ( Rc Coroutine ) h ( rc_clone [Coroutine] . l main )
    : Coroutine co ( rc_get [Coroutine] h )
    ( vec_push [Value] . co st @ Value { Nil } )
    ( co_put co CO_TOP 1 )
    ( co_put co CO_DEPTH 0 )
    ?? ( call_value . l vm co f args 0 ) {
        T _at → { ^ @ !v String { T 0 } }
        F e0 → {
            // The frames of the error are still there.
            : String trace ( string_new )
            ( traceback . l vm co 0 trace )
            : ( Rc Coroutine ) t ( rc_clone [Coroutine] h )
            : ~ Value e ( mem_dup e0 )
            = . . l vm handled F
            ( co_put co CO_DEPTH 0 )
            ?? ( close_coroutine . l vm t e ) { T x → { = e x } F x → { = e x } }
            ( co_put co CO_STATUS ST_RUNNING )
            ( co_put co CO_NNY 1 )
            : ~ String text ( string_new )
            ?? e {
                Str x → { = text ( string_clone . ( rc_get [LStr] x ) text ) }
                _ → {
                    ? ! ( is_nil ( metamethod . l vm e EV_TOSTRING ) ) {
                        ?? ( tostring . l vm co e ) { T s2 → { ^ @ !v String { F s2 } } F _e → {} }
                    } {}
                    ( string_push_str text `(error object is a ` )
                    ( string_push_str text ( type_name e ) )
                    ( string_push_str text ` value)` )
                }
            }
            ( string_push_char text 10 )
            ( string_append text trace )
            ^ @ !v String { F text }
        }
    }
}

// What is buffered goes out.
@ lua_close inout Lua l → v {
    : ( Rc Coroutine ) h ( rc_clone [Coroutine] . l main )
    ( finalize_all . l vm ( rc_get [Coroutine] h ) )
    ( flush_files . l vm )
    ( flush )
}
