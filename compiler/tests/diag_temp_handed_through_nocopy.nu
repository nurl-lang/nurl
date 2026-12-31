// diag_temp_handed_through_nocopy.nu — a part of a temporary that cannot be
// copied is not borrowed past the call either where another call hands the
// temporary on.
//
// `( part ( whole ( mkh 7 ) ) )`: `whole` hands back what it is given, `part`
// a part of that, and nothing is left that could release the rest. Each is
// refused with the fix, as `( part ( mkh 7 ) )` is. What a name holds is
// released with the name: the controls at the bottom compile.

$ `stdlib/core/io.nu`

: Lock { i n }

% Drop Lock { @ drop Lock l → v { ( nurl_print `~` ) } }

: H { Lock l i k }

@ mk i n → Lock { ^ @ Lock { n } }

@ mkh i n → H { ^ @ H { ( mk n ) n } }

@ whole H h → H { ^ h }

@ named H h → H { : H q h ^ q }

@ gid [T] T h → T { ^ h }

@ part H h → Lock { ^ . h l }

@ main → i {
    ( nurl_println_int . ( part ( whole ( mkh 1 ) ) ) n )
    ( nurl_println_int . ( part ( named ( mkh 2 ) ) ) n )
    ( nurl_println_int . ( part ( whole ( gid [H] ( mkh 3 ) ) ) ) n )
    ( nurl_println_int . ( part ( whole @ H { ( mk 4 ) 4 } ) ) n )
    : Lock l ( mk 5 )
    ( nurl_println_int . ( part ( whole @ H { l 5 } ) ) n )
    // Controls: the owner is a binding.
    : H q ( mkh 6 )
    ( nurl_println_int . ( part ( whole ( named q ) ) ) n )
    ( nurl_println_int . ( part ( named q ) ) n )
    ^ 0
}
