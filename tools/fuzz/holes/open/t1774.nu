$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println `drop` ) } }

@ mk i n → K { ^ @ K { n ( string_from `text` ) } }

@ pick ( Vec K ) v b c → ?K { ? c { ^ ( vec_get [K] v 0 ) } {} ^ @ ?K { T ( mk 2 ) } }

@ q ( Vec K ) v b c → ?K { ?? ( pick v c ) { T e → { ^ @ ?K { T e } } F → {} } ^ @ ?K { F } }

@ main → i {
    : ( Vec K ) v ( vec_new [K] )
    ( vec_push [K] v ( mk 1 ) )
    : ?K o ( q v T )
    ^ 0
}
