// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// A `sink` parameter, or the payload of one, that an arm names goes with the
// join's binding: to a `sink`, or back to the caller, by the binding's name, by a
// block or by an arm. So does what the caller lent, as a lend.
// map: §7.6 | A2 | runs-clean | - | a join's binding over a sink parameter is handed on, or back, once (AGORA-1580)
$ `stdlib/core/string.nu`

: ~ i ended 0

: N { String s i n }

% Drop N { @ drop N x → v { = ended + ended . x n } }

@ mk i n → N { ^ @ N { ( string_from `a text of its own, long enough` ) n } }

@ look N x → i { ^ . x n }

@ eat sink N x → i { ^ . x n }

@ whole b c sink N q → i { : N e ? c q ( mk 20 ) ^ ( eat e ) }

@ whole_mut b c sink N q → i { : ~ N e ? c q ( mk 20 ) ^ ( eat e ) }

@ payload sink ? N w → i { : N e ?? w { T d → d F → ( mk 20 ) } ^ ( eat e ) }

@ payload_mut sink ? N w → i { : ~ N e ?? w { T d → d F → ( mk 20 ) } ^ ( eat e ) }

@ back_block b c sink N q → N { : N e ? c q ( mk 20 ) ^ { e } }

@ back_arm b d sink ? N w → N { : N e ?? w { T d2 → d2 F → ( mk 20 ) } ^ ? d e ( mk 40 ) }

@ lent_name b c N p → N { : N e ? c p ( mk 20 ) ^ e }

@ lent_block b c N p → N { : N e ? c p ( mk 20 ) ^ { e } }

@ lent_arm b c b d N p → N { : ~ N e ? c p ( mk 20 ) ^ ? d e ( mk 40 ) }

@ want i got i n s what → v {
    ? != got n { ( nurl_eprintln ( nurl_str_cat4 `probe check failed: ` what ` gave ` ( nurl_str_int got ) ) ) } {}
}

@ taken → i {
    : ~ i a + ( whole T ( mk 1 ) ) ( whole F ( mk 1 ) )
    = a + a + ( whole_mut T ( mk 1 ) ) ( whole_mut F ( mk 1 ) )
    = a + a + ( payload @ ?N { T ( mk 1 ) } ) ( payload @ ?N { F } )
    ^ + a + ( payload_mut @ ?N { T ( mk 1 ) } ) ( payload_mut @ ?N { F } )
}

@ back → i {
    : N a ( back_block T ( mk 1 ) )
    : N b ( back_block F ( mk 1 ) )
    : N c ( back_arm T @ ?N { T ( mk 1 ) } )
    : N d ( back_arm F @ ?N { T ( mk 1 ) } )
    ^ + + + ( look a ) ( look b ) ( look c ) ( look d )
}

@ lent N p → i {
    : N a ( lent_name T p )
    : N b ( lent_block T p )
    : N c ( lent_block F p )
    : N d ( lent_arm T T p )
    : N e ( lent_arm T F p )
    ^ + + + + ( look a ) ( look b ) ( look c ) ( look d ) ( look e )
}

@ main → i {
    ( want ( taken ) 84 `taken` )
    ( want ended 86 `the end of taken` )
    = ended 0
    ( want ( back ) 62 `back` )
    ( want ended 64 `the end of back` )
    = ended 0
    {
        : N p ( mk 100 )
        ( want ( lent p ) 360 `lent` )
        ( want ended 60 `the end of lent` )
    }
    ( want ended 160 `the end of what was lent` )
    ^ 0
}
