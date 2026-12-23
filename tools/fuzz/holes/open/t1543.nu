$ `stdlib/core/string.nu`

: P { String a String b }

@ mk s x → String { ^ ( string_from x ) }

@ g b c → !String i { ? c { ^ @ !String i { T ( mk `given` ) } } {} ^ @ !String i { F 3 } }

@ f b c → !P i { ^ @ !P i { T @ P { ( mk `the first field` ) \ ( g c ) } } }

@ main → i { ?? ( f F ) { T y → { ^ 1 } F e → { ^ - e 3 } } }
