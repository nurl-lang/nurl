// rc_lent_inside_a_struct_outlives_a_new_value_of_its_lender_runs_clean: `: B z ( f c p )  = p ( mk 2 )`, `B { ( Rc String ) f i k }` holds `p`'s handle where `c`, one of its own where not.
// Closed: nurlc stopped with an internal error, "has no key for its borrower". AGORA-1918.
// map: §7.6 | A2 | runs-clean | - | a value a new one replaces goes to the struct that was lent it, told by its `Rc`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

: B { ( Rc String ) f i k }

@ mk i n → ( Rc String ) { ^ ( rc_new [String] ( st n ) ) }

@ us ( Rc String ) x → i { ^ ( string_len ( rc_get [String] x ) ) }

@ pick b c ( Rc String ) x → ( Rc String ) { ? c { ^ x } {} ^ ( mk 2 ) }

@ f b c inout ( Rc String ) a → B { ^ @ B { ( pick c a ) 1 } }

@ main → i {
    : ~ ( Rc String ) p ( mk 1 )
    : B z ( f T p )
    = p ( mk 2 )
    ( nurl_println_int + * 100 ( us . z f ) ( us p ) )
    : B y ( f F p )
    = p ( mk 1 )
    ( nurl_println_int + * 100 ( us . y f ) ( us p ) )
    ^ 0
}
