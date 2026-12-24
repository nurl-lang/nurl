$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_println `drop` ) } }

@ mk i n → K { ^ @ K { n ( string_from `text` ) } }

@ pick ( Vec K ) v b c → ?K { ? c { ^ ( vec_get [K] v 0 ) } {} ^ @ ?K { T ( mk 2 ) } }

@ eat sink K h → v { ( nurl_println_int . h n ) }

@ main → i {
    : ( Vec K ) v ( vec_new [K] )
    ( vec_push [K] v ( mk 1 ) )
    : ?K o ( pick v T )
    ?? o { T e → { ( eat e ) } F → {} }
    ^ 0
}
