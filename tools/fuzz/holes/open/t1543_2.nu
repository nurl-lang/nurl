$ `stdlib/core/string.nu`

@ mk s x → String { ^ ( string_from x ) }

@ g b c → !String i { ? c { ^ @ !String i { T ( mk `given` ) } } {} ^ @ !String i { F 3 } }

@ two String a String b → i { ^ + ( string_len a ) ( string_len b ) }

@ f b c → !i i { ^ @ !i i { T ( two ( mk `the first argument` ) \ ( g c ) ) } }

@ main → i { ?? ( f F ) { T y → { ^ 1 } F e → { ^ - e 3 } } }
