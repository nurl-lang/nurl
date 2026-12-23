// Inside a function a parameter's name means the parameter, its function's
// own name included (AGORA-1549). The function was defined over it in the
// body's scope, so such a parameter was read with the function's result
// type: an unsigned one compared signed, a narrow one used as a wide one
// (IR that LLVM refuses), a Vec refused as a number, and a `??` over an
// option or a result one matched by the function's payload types.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ above u32 above → i32 { ^ ? > above 5 # i32 1 # i32 0 }

@ next u next → i { ^ + # i next 1 }

@ count ( Vec i ) count → i { ^ ( vec_len [i] count ) }

@ size s size → i { ^ ( nurl_str_len size ) }

@ text i text → s { ^ ? > text 1 `many` `one` }

@ opt ? String opt → ?i { ^ ?? opt { T t → @ ?i { T ( string_len t ) } F → @ ?i { F 0 } } }

@ res ! String i res → !i s { ^ ?? res { T t → @ !i s { T ( string_len t ) } F e → @ !i s { F `no text` } } }

@ call ( @ i i ) call → s { ^ ? == ( call 4 ) 5 `called` `not called` }

@ add inout i add → v { = add + add 1 }

@ keep sink String keep → i { ^ ( string_len keep ) }

@ down i n → i { ^ ? <= n 0 0 + 1 ( down - n 1 ) }

@ main → i {
    ( nurl_println_int # i ( above # u32 4278190080 ) )
    ( nurl_println_int ( next # u 200 ) )
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 3 )
    ( nurl_println_int ( count v ) )
    ( nurl_println_int ( size `four` ) )
    ( nurl_println ( text 2 ) )
    ( nurl_println_int ?? ( opt @ ?String { T ( string_from `twelve` ) } ) { T n → n F → -1 } )
    ( nurl_println_int ?? ( res @ !String i { T ( string_from `a result` ) } ) { T n → n F e → -1 } )
    ( nurl_println ?? ( res @ !String i { F 7 } ) { T n → `a number` F e → e } )
    ( nurl_println ( call \ i x → i { ^ + x 1 } ) )
    : ~ i k 41
    ( add k )
    ( nurl_println_int k )
    ( nurl_println_int ( keep ( string_from `kept` ) ) )
    ( nurl_println_int ( down 9 ) )
    ^ 0
}
