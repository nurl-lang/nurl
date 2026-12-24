// A result whose payload is an option of a struct, `!?A E` with E one that
// owns memory, given to a function: its registration twin is named for the
// option's shape, and that name kept the struct's `%` in the middle, which is
// no LLVM identifier (AGORA-1667).

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: Bad { String m }
: P2 { i a i b }
: Buf { ( Vec u ) b }
: Hold { ? P2 p }
// Named as LLVM names a float: the two types' names stay apart.
: double { i a }
// …and a struct called AP from a pointer to an A.
: A { i a }
: AP { i a i b i c }

@ bad → Bad { ^ @ Bad { ( string_from `no` ) } }

@ look i k → !?P2 Bad {
    ? == k 0 { ^ @ !?P2 Bad { F ( bad ) } } {}
    ? == k 1 { ^ @ !?P2 Bad { T @ ?P2 { F } } } {}
    ^ @ !?P2 Bad { T @ ?P2 { T @ P2 { 1 k } } }
}

@ say ! ? P2 Bad r → v {
    ?? r {
        T o → { ?? o { T x → ( nurl_print ( nurl_str_int + . x a . x b ) ) F → ( nurl_print `none` ) } }
        F e → { ( nurl_print `failed: ` ) ( nurl_print ( string_data . e m ) ) }
    }
}

@ good [A] ! A Bad r → b { ^ ?? r { T _ → T F _ → F } }

@ bytes i n → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u k ) = k + k 1 }
    ^ v
}

@ view ( Vec u ) v → !?( Slice u ) Bad { ^ @ !?( Slice u ) Bad { T @ ?( Slice u ) { T ( slice_from_vec [u] v ) } } }

@ view_len ! ? ( Slice u ) Bad r → i { ^ ?? r { T o → ?? o { T x → ( slice_len [u] x ) F → -1 } F _ → -2 } }

@ buf → !?Buf Bad { ^ @ !?Buf Bad { T @ ?Buf { T @ Buf { ( bytes 1 ) } } } }

@ buf_len ! ? Buf Bad r → i { ^ ?? r { T o → ?? o { T x → ( vec_len [u] . x b ) F → -1 } F _ → -2 } }

@ text → !?String Bad { ^ @ !?String Bad { T @ ?String { T ( string_from `text` ) } } }

@ show ! ? String Bad r → v { ?? r { T o → { ?? o { T x → ( nurl_print ( string_data x ) ) F → {} } } F _ → {} } }

@ held → !?Hold Bad { ^ @ !?Hold Bad { T @ ?Hold { T @ Hold { @ ?P2 { T @ P2 { 3 4 } } } } } }

@ held_sum ! ? Hold Bad r → i { ^ ?? r { T o → ?? o { T h → ?? . h p { T x → + . x a . x b F → -1 } F → -2 } F _ → -3 } }

@ dbl → !?double Bad { ^ @ !?double Bad { T @ ?double { T @ double { 41 } } } }

@ dbl_of ! ? double Bad r → i { ^ ?? r { T o → ?? o { T x → . x a F → -1 } F _ → -2 } }

@ flt → !?f Bad { ^ @ !?f Bad { T @ ?f { T 1.5 } } }

@ flt_of ! ? f Bad r → f { ^ ?? r { T o → ?? o { T x → x F → 0.0 } F _ → 0.0 } }

@ ap → !?AP Bad { ^ @ !?AP Bad { T @ ?AP { T @ AP { 1 2 3 } } } }

@ ap_sum ! ? AP Bad r → i { ^ ?? r { T o → ?? o { T x → + + . x a . x b . x c F → -1 } F _ → -2 } }

unsafe @ ptr_none → !?*A Bad { ^ @ !?*A Bad { T @ ?*A { F } } }

unsafe @ ptr_is ! ? * A Bad r → i { ^ ?? r { T o → ?? o { T _ → 1 F → 0 } F _ → -2 } }

@ yn b x → v { ( nurl_print ? x ` T` ` F` ) }

unsafe @ main → i {
    ( nurl_print `plain ` ) ( say ( look 2 ) )
    ( nurl_print ` ` ) ( say ( look 1 ) )
    ( nurl_print ` ` ) ( say ( look 0 ) )
    ( nurl_print `\ngeneric` ) ( yn ( good [? P2] ( look 2 ) ) ) ( yn ( good [? P2] ( look 0 ) ) )
    : ( Vec u ) two ( bytes 2 )
    ( nurl_print `\nslice ` ) ( nurl_print ( nurl_str_int ( view_len ( view two ) ) ) )
    ( nurl_print `\nvec ` ) ( nurl_print ( nurl_str_int ( buf_len ( buf ) ) ) )
    ( nurl_print `\nstring ` ) ( show ( text ) )
    ( nurl_print `\nnested ` ) ( nurl_print ( nurl_str_int ( held_sum ( held ) ) ) )
    ( nurl_print `\ndouble ` ) ( nurl_print ( nurl_str_int ( dbl_of ( dbl ) ) ) ) ( yn > ( flt_of ( flt ) ) 1.25 )
    ( nurl_print `\npointer ` ) ( nurl_print ( nurl_str_int ( ptr_is ( ptr_none ) ) ) ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int ( ap_sum ( ap ) ) ) )
    ( nurl_print `\n` )
    ^ 0
}
