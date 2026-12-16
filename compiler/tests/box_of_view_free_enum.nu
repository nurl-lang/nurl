// A `Box` of an enum none of whose variants holds a view (a tree of numbers
// whose nodes own their children's Boxes) holds no view: a function handing
// back a Box made of its argument views nothing of it (its summary's
// `rviews` names no parameter, __src_tys_hold_view; core_ir.sh asks it).
// Before, an enum type argument of a library handle was taken to hold
// views, as a struct's is not when none of its fields can.
$ `stdlib/core/box.nu`

: | Expr {
    Num i
    Add ( Box Expr ) ( Box Expr )
}

@ wrap Expr e → ( Box Expr ) { ^ ( box_new [Expr] e ) }

@ make i k → ( Box Expr ) {
    : Expr n @ Expr { Num k }
    ^ ( wrap n )
}

@ sum ( Box Expr ) e → i {
    ?? ( box_get [Expr] e ) {
        Num n → { ^ n }
        Add l r → { ^ + ( sum l ) ( sum r ) }
    }
}

@ main → i {
    : ( Box Expr ) a ( make 2 )
    : ( Box Expr ) b ( make 3 )
    : ( Box Expr ) t ( wrap @ Expr { Add a b } )
    ^ - ( sum t ) 5
}
