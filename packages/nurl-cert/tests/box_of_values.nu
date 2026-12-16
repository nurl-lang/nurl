// (AGORA-1299) The standard library's `Box T`, a proved row: `box_new`, a
// block of one value (B.box_new_refines), and `box_get`, its value lent
// (B.box_get_refines); the Box dropped where its scope ends. A Box of a
// struct and one of a number, read and handed on; an option handed back
// early by `\` where it is `None`.

$ `stdlib/core/box.nu`

: Pt { i x i y }

@ boxed i a i b → ( Box Pt ) { ^ ( box_new [Pt] @ Pt { a b } ) }

@ half i n → ?i {
    ? == n 0 { ^ @ ?i { F 0 } } {}
    ^ @ ?i { T / n 2 }
}

@ quarter i n → ?i {
    : i h \ ( half n )
    ^ ( half h )
}

@ main → i {
    : ( Box Pt ) p ( boxed 3 4 )
    : Pt q ( box_get [Pt] p )
    : ( Box i ) k ( box_new [i] 7 )
    : i s + + . q x . q y ( box_get [i] k )
    ?? ( quarter s ) {
        T v → { ^ - v 3 }
        F _ → { ^ 1 }
    }
}
