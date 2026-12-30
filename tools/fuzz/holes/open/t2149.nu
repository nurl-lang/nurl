// right: 0
$ `stdlib/core/vec.nu`

: X { i n }

: ~ i g_made 0

: ~ i g_gone 0

% Drop X { @ drop X x → v { = g_gone + g_gone . x n } }

@ mk i n → X { = g_made + g_made n ^ @ X { n } }

: | OE { Has ? X No }

@ run ( Vec X ) v OE o → v { ?? o { Has q → ?? q { T a → { : ~ X b a ( vec_push [X] v b ) } F → {} } No → {} } }

@ main → i {
    { : ( Vec X ) v ( vec_new [X] ) : OE o @ OE { Has @ ?X { T ( mk 100 ) } } ( run v o ) }
    ( nurl_println_int - g_gone g_made )
    ^ 0
}
