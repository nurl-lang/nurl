// An option of an option, and a result, by itself or behind options, is a type
// argument as any other type is (AGORA-1517).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/box.nu`
$ `stdlib/std/hashmap.nu`

: Held [A] { A x i k }

@ own [A] A x → A { ^ x }

@ text i n → String { ^ ( string_from ( nurl_str_cat `text ` ( nurl_str_int n ) ) ) }

@ len ! String i r → i { ^ ?? r { T x → ( string_len x ) F e → e } }

@ parse i n → !String i { ^ ? > n 0 @ !String i { T ( text n ) } @ !String i { F 100 } }

@ main → i {
    : ( Vec ! String i ) v ( vec_new [! String i] )
    ( vec_push [! String i] v ( parse 1 ) )
    ( vec_push [! String i] v ( parse 0 ) )
    : ~ i sum 0
    ~ r v { = sum + sum ( len r ) }
    ( nurl_println_int sum )
    ?? ( vec_get [! String i] v 1 ) { T r → ( nurl_println_int ( len r ) ) F → {} }

    : ( Vec ?? i ) w ( vec_new [?? i] )
    ( vec_push [?? i] w @ ?? i { T @ ?i { T 7 } } )
    ( vec_push [?? i] w @ ?? i { T @ ?i { F } } )
    ( vec_push [?? i] w @ ?? i { F } )
    ~ o w { ( nurl_println_int ?? o { T p → ?? p { T n → n F → 0 } F → -1 } ) }

    : ( HashMap i ? ! i String ) m ( map_new [i ? ! i String] )
    ( map_set [i ? ! i String] m 1 @ ?!i String { T @ !i String { F ( text 22 ) } } \ i k → i { ^ k } \ i a i b → b { ^ == a b } )
    ?? ( map_get [i ? ! i String] m 1 \ i k → i { ^ k } \ i a i b → b { ^ == a b } ) {
        T o → ?? o { T r → ?? r { T n → ( nurl_println_int n ) F e → ( nurl_println ( string_data e ) ) } F → {} }
        F → {}
    }

    : ( Box ! ? String i ) b ( box_new [! ? String i] @ !?String i { T @ ?String { T ( text 333 ) } } )
    ( nurl_println_int ?? ( box_get [! ? String i] b ) { T o → ?? o { T x → ( string_len x ) F → 0 } F e → e } )

    : ( Held ! i String ) h @ ( Held ! i String ) { ( own [! i String] @ !i String { T 5 } ) 6 }
    ( nurl_println_int + . h k ?? . h x { T n → n F e → ( string_len e ) } )
    ^ 0
}
