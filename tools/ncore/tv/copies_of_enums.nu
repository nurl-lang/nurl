// (AGORA-2051) Enums whose copies nurlc makes: a payload that is a handle, one in a box of its
// own, two in one variant, others of the enum itself in one; variants that own nothing between
// them. And a copy that may panic, with another before it in the panic journal.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Pair { String a String b }

: | Tree { Leaf Num i Text String Both String ( Vec i ) Boxed Pair Node ( Vec Tree ) }

: Loud { String s i n }

// Its copy may panic, and it has a destructor of its own.
@ Loud_share Loud l → Loud {
    ? == . l n 3 { ( panic `no copy` ) } {}
    ^ @ Loud { ( string_clone . l s ) + . l n 1 }
}

@ Loud_drop sink Loud l → v { ? > . l n 9 { ( nurl_println `gone` ) } {} }

: | Two { None Some Loud Loud Three Loud Loud Loud }

: Holds { Tree t Two w }

@ dup Holds h → Holds { ^ ( mem_dup h ) }

@ size Tree t → i {
    ^ ?? t { Leaf → 0 Num n → n Text s → ( string_len s ) Both s v → + ( string_len s ) ( vec_len [i] v ) Boxed p → ( string_len . p b ) Node k → ( vec_len [Tree] k ) }
}

@ main → i {
    : ( Vec Tree ) kids ( vec_new [Tree] )
    ( vec_push [Tree] kids @ Tree { Text ( string_from `abc` ) } )
    ( vec_push [Tree] kids @ Tree { Boxed @ Pair { ( string_from `x` ) ( string_from `yz` ) } } )
    ( vec_push [Tree] kids @ Tree { Both ( string_from `q` ) ( vec_new [i] ) } )
    : Holds h @ Holds { @ Tree { Node kids } @ Two { Some @ Loud { ( string_from `l` ) 1 } @ Loud { ( string_from `m` ) 3 } } }
    ( nurl_println_int ( size . h t ) )
    ?? ( recover \ → v { : Holds g ( dup h ) ( nurl_println_int ( size . g t ) ) } ) { T u → {} F p → { ( nurl_println `stopped` ) } }
    ^ 0
}
