// AGORA-1644: a struct of numbers alone, read out of one Vec's element and
// pushed into another, is copied: both Vecs keep their own.
$ `stdlib/core/vec.nu`

: Box { i left i top f score }

@ best_of ( Vec Box ) boxes → ( Vec Box ) {
    : ( Vec Box ) keep ( vec_new [Box] )
    : ~ i k 0
    ~ < k ( vec_len [Box] boxes ) {
        : Box b ?? ( vec_get [Box] boxes k ) { T x → x F _ → @ Box { 0 0 0.0 } }
        ( vec_push [Box] keep b )
        ? > . b left 1 { ( vec_push [Box] keep b ) } {}
        = k + k 1
    }
    ^ keep
}

@ main → i {
    : ( Vec Box ) boxes ( vec_new [Box] )
    ( vec_push [Box] boxes @ Box { 1 2 0.5 } )
    ( vec_push [Box] boxes @ Box { 3 4 0.25 } )
    : ( Vec Box ) kept ( best_of boxes )
    ^ - + ( vec_len [Box] kept ) ( vec_len [Box] boxes ) 5
}
