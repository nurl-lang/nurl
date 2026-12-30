// (AGORA-2051) The state of an `Hd` has a closure in it, which may hold a view: so the core IR
// says of `another`, which makes one more owner, that its result holds what its argument views
// (`rviews=:%0`). The result is its caller's own all the same: `size` releases it, once.
$ `stdlib/core/string.nu`
$ `stdlib/core/rcbox.nu`

: State { ( @ i i ) f String s }

: Hd { ( Shared State ) c }

@ Hd_share Hd h → Hd { ^ @ Hd { ( shared_clone [State] . h c ) } }

@ Hd_drop sink Hd h → v {}

@ another Hd h → Hd { ^ ( Hd_share h ) }

// SAFETY: a state with a closure in it asks for the word, since the closure may
// hold a view. This one holds `n`, a number.
unsafe @ made i n → Hd { ^ @ Hd { ( shared_new [State] @ State { \ i x → i { ^ + x n } ( string_from `s` ) } ) } }

// SAFETY: `e` owns the state for as long as `p` is read.
unsafe @ size Hd h i k → i {
    : Hd e ( another h )
    ? > k 0 { ^ k } {}
    : *State p ( shared_ptr [State] . e c )
    ^ ( string_len . p s )
}

@ main → i {
    : Hd h ( made 2 )
    : Hd e ( mem_dup h )
    ( nurl_println_int + ( size e 0 ) ( size h 1 ) )
    ^ 0
}
