$ `stdlib/core/string.nu`

@ mk s x → String { ^ ( string_from x ) }

@ eat sink String s → v {}

@ g b c → !String i { ? c { ^ @ !String i { T ( mk `g long enough to be on the heap` ) } } {} ^ @ !String i { F 3 } }

@ f b c → !i i { : !String i q ( g c ) : String r \ q ( eat r ) ^ @ !i i { T 1 } }

@ main → i { ?? ( f T ) { T n → { ^ 0 } F e → { ^ e } } }
