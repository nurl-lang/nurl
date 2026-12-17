$ `stdlib/core/vec.nu`
// (AGORA-1323) Numbers stored into the fields of a struct: one taken
// `inout` (a middle field and the last), one of the function's own, and one
// with a buffer beside the number. Each store takes the struct apart down
// to the field, gives the field a number the model does not track, and
// makes the struct again (A2's `unpair`, `pair`); a branch on the field
// after the store reads that number, never the one before it. The program
// is proved whole.
: Tri { i a i b i c }
: Bag { ( Vec i ) items i n }

@ set_mid inout Tri t i v → v {
    = . t b v
}

@ set_last inout Tri t i v → v {
    = . t c + v 1
}

@ bag_count inout Bag g i x → v {
    = . g n + . g n x
}

@ main → i {
    : ~ Tri t @ Tri { 1 2 3 }
    ( set_mid t 7 )
    ( set_last t 8 )
    = . t a 4
    ? == . t a 4 { ( puts `four` ) } { ( puts `not four` ) }
    : ~ Bag g @ Bag { ( vec_new [i] ) 0 }
    ( bag_count g 5 )
    ( bag_count g 6 )
    ^ - + . t b . g n 9
}
