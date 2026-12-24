// write_back_panicking_destructor.nu — a value copied out through a pointer, a
// field of the copy replaced, the copy written back: what the field replaced is
// released after the new value is in the slot. Its destructor panics here; the
// slot's owner then releases the new value, and the old one is released once.
// (Released before the write-back, the slot still held it and the Vec's end
// released it again: AGORA-1393. The sanitizer corpus runs this too.)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: P { i n }

% Drop P {
    @ drop P e → v {
        ( nurl_print `drop ` )
        ( nurl_println_int . e n )
        ? == . e n 3 { ( nurl_panic `in a destructor` ) } {}
    }
}

: E { String s P p }

: Rec { ? E r i k }

: RecV { ( Vec E ) r i k }

@ elem i n → E { ^ @ E { ( string_from `on the heap, long enough to be there` ) @ P { n } } }

@ opt i n → ?E { ^ @ ?E { T ( elem n ) } }

@ vec i n → ( Vec E ) {
    : ( Vec E ) v ( vec_new [E] )
    ( vec_push [E] v ( elem n ) )
    ^ v
}

unsafe @ option_field ( Vec Rec ) a → v {
    : *Rec p ( vec_data [Rec] a )
    : ~ Rec c . p 0
    = . c r ( opt 7 )
    = . p 0 c
}

unsafe @ replaced_twice ( Vec Rec ) a → v {
    : *Rec p ( vec_data [Rec] a )
    : ~ Rec c . p 0
    = . c r ( opt 5 )
    = . c r ( opt 7 )
    = . p 0 c
}

unsafe @ replaced_in_an_arm ( Vec Rec ) a b yes → v {
    : *Rec p ( vec_data [Rec] a )
    : ~ Rec c . p 0
    ? yes { = . c r ( opt 7 ) } {}
    = . p 0 c
}

unsafe @ put_back_by_a_call ( Vec Rec ) a → v {
    : *Rec p ( vec_data [Rec] a )
    : ~ Rec c . p 0
    = . c r ( opt 7 )
    ( vec_put_back [Rec] a 0 c )
}

unsafe @ vec_field ( Vec RecV ) a → v {
    : *RecV p ( vec_data [RecV] a )
    : ~ RecV c . p 0
    = . c r ( vec 7 )
    = . p 0 c
}

// Three fields replaced: each old value is released once, whichever one's
// destructor panics.
: Three { ? E a ( Vec E ) b ? E d i k }

unsafe @ three_fields ( Vec Three ) v b by_call → v {
    : *Three p ( vec_data [Three] v )
    : ~ Three c . p 0
    = . c a ( opt 7 )
    = . c b ( vec 8 )
    = . c d ( opt 9 )
    ? by_call { ( vec_put_back [Three] v 0 c ) } { = . p 0 c }
}

@ three i x i y i z b by_call → v {
    : ( Vec Three ) v ( vec_new [Three] )
    ( vec_push [Three] v @ Three { ( opt x ) ( vec y ) ( opt z ) 1 } )
    ( say `three fields` ( recover \ → v { ( three_fields v by_call ) } ) )
}

@ say s name ! v PanicInfo r → v {
    ( nurl_print name )
    ( nurl_println ?? r { T _ → `: no panic` F _ → `: panicked` } )
}

// Each over a slot whose old value's destructor panics (3), then over one
// whose destructor does not (4).
@ options s name ( @ v ( Vec Rec ) ) f → v {
    : ~ i n 3
    ~ < n 5 {
        : ( Vec Rec ) a ( vec_new [Rec] )
        ( vec_push [Rec] a @ Rec { ( opt n ) 1 } )
        ( say name ( recover \ → v { ( f a ) } ) )
        = n + n 1
    }
}

@ main → i {
    ( options `an option's field` \ ( Vec Rec ) a → v { ( option_field a ) } )
    ( options `replaced twice` \ ( Vec Rec ) a → v { ( replaced_twice a ) } )
    ( options `replaced in an arm` \ ( Vec Rec ) a → v { ( replaced_in_an_arm a T ) } )
    ( options `put back by a call` \ ( Vec Rec ) a → v { ( put_back_by_a_call a ) } )
    // (Not replaced: the slot keeps its value.)
    : ( Vec Rec ) b ( vec_new [Rec] )
    ( vec_push [Rec] b @ Rec { ( opt 4 ) 1 } )
    ( say `not replaced` ( recover \ → v { ( replaced_in_an_arm b F ) } ) )
    : ( Vec RecV ) a ( vec_new [RecV] )
    ( vec_push [RecV] a @ RecV { ( vec 4 ) 1 } )
    ( say `a Vec's field` ( recover \ → v { ( vec_field a ) } ) )
    ( three 3 4 5 F )
    ( three 4 3 5 F )
    ( three 4 5 3 F )
    ( three 4 5 6 F )
    ( three 3 4 5 T )
    ( three 4 3 5 T )
    ( three 4 5 6 T )
    ^ 0
}
