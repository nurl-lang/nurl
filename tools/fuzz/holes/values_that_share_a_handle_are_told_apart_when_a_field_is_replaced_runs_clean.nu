// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// Two values may hold one `Arc`: its address says of neither which it is. The
// store ends the value it replaces, and `keep`, which reads the other one,
// goes on; each value ends once.
// map: §7.6 | A2 | runs-clean | - | a value is told from another by what it alone owns, not by a handle both share (AGORA-1472)
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

: ~ i sum 0

: Item { ( Arc i ) shared String text i n }

% Drop Item { @ drop Item x → v { = sum + sum . x n } }

: Mark { ( Arc i ) shared i n }

% Drop Mark { @ drop Mark x → v { = sum + sum . x n } }

: | E { Held ( Arc i ) i String Bare i }

@ value E e → i { ^ ?? e { Held a n t → n Bare n → n } }

% Drop E { @ drop E e → v { = sum + sum ( value e ) } }

: Plain { ( Arc i ) shared ? String text i n }

: Wrap { ( Arc i ) shared }

: | W { Under Wrap String Off }

: Ws { W a W b }

@ under ( Arc i ) r i n → W { : ( Arc i ) s ( arc_clone [i] r ) ^ @ W { Under @ Wrap { s } ( text n ) } }

@ digit W w → i { ^ ?? w { Under a t → - ( nurl_str_get ( string_data t ) 31 ) 48 Off → 0 } }

: Items { Item a Item b }

: Marks { Mark a Mark b }

: Es { E a E b }

: Plains { Plain a Plain b }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int n ) ) ) }

@ item ( Arc i ) r i n → Item { : ( Arc i ) s ( arc_clone [i] r ) ^ @ Item { s ( text n ) n } }

@ mark ( Arc i ) r i n → Mark { : ( Arc i ) s ( arc_clone [i] r ) ^ @ Mark { s n } }

@ held ( Arc i ) r i n → E { : ( Arc i ) s ( arc_clone [i] r ) ^ @ E { Held s n ( text n ) } }

@ plain ( Arc i ) r i n → Plain { : ( Arc i ) s ( arc_clone [i] r ) ^ @ Plain { s @ ?String { T ( text n ) } n } }

@ eat sink Plain x → i { ^ ?? . x text { T s → ( nurl_str_get ( string_data s ) 31 ) F → 0 } }

@ want i got i n s what → v {
    ? != got n { ( nurl_eprintln ( nurl_str_cat4 `probe check failed: ` what ` gave ` ( nurl_str_int got ) ) ) } {}
}

@ replaced ( Arc i ) r b c → v {
    : ~ Items h @ Items { ( item r 1 ) ( item r 2 ) }
    : Item keep ? c . h a . h b
    = . h b ( item r 4 )
    ( want sum ? c 2 0 `an item's store` )
    ( want . keep n ? c 1 2 `the item kept` )
    ( want ( nurl_str_get ( string_data . . h a text ) 31 ) 49 `the other item` )
    = sum 0
    : ~ Marks m @ Marks { ( mark r 1 ) ( mark r 2 ) }
    : Mark kept ? c . m a . m b
    = . m b ( mark r 4 )
    ( want sum ? c 2 0 `a mark's store` )
    ( want . kept n ? c 1 2 `the mark kept` )
    = sum 0
    : ~ Es e @ Es { ( held r 1 ) ( held r 2 ) }
    : E which ? c . e a . e b
    = . e b ( held r 4 )
    ( want sum ? c 2 0 `an enum's store` )
    ( want ( value which ) ? c 1 2 `the enum kept` )
    = sum 0
    // (…the handle in a struct of its own)
    : ~ Ws w @ Ws { ( under r 1 ) ( under r 2 ) }
    : W wrapped ? c . w a . w b
    = . w b ( under r 4 )
    ( want ( digit wrapped ) ? c 1 2 `the wrapped one kept` )
    ( want ( digit . w a ) 1 `the other wrapped one` )
}

// (…and what is handed on leaves the field's new value where it is.)
@ handed_on ( Arc i ) r → v {
    : ~ Plains h @ Plains { ( plain r 1 ) ( plain r 2 ) }
    : Plain keep . h b
    = . h b ( plain r 4 )
    ( want ( eat keep ) 50 `what was handed on` )
    ( want ?? . . h b text { T s → ( nurl_str_get ( string_data s ) 31 ) F → 0 } 52 `the new value` )
}

// (A number given to `keep` makes it no other value: the field's goes with it.)
@ handed_on_changed ( Arc i ) r → v {
    : ~ Plains h @ Plains { ( plain r 1 ) ( plain r 2 ) }
    : ~ Plain keep . h b
    = . keep n 9
    ( want ( eat keep ) 50 `what was changed and handed on` )
}

// (…and one that shares all it owns with the new value is not that one.)
: Num { ( Arc i ) shared i n }

: Nums { Num a Num b }

@ num ( Arc i ) r i n → Num { : ( Arc i ) s ( arc_clone [i] r ) ^ @ Num { s n } }

@ eat_num sink Num x → i { ^ . x n }

@ num_handed_on ( Arc i ) r → v {
    : ~ Nums h @ Nums { ( num r 1 ) ( num r 2 ) }
    : Num keep . h b
    = . h b ( num r 4 )
    ( want ( eat_num keep ) 2 `the number handed on` )
    ( want . . h b n 4 `the new number` )
}

@ main → i {
    : ( Arc i ) r ( arc_new [i] 7 )
    ( replaced r T )
    ( want sum 15 `the end` )
    = sum 0
    ( replaced r F )
    ( want sum 21 `the other end` )
    ( handed_on r )
    ( handed_on_changed r )
    ( num_handed_on r )
    ( want ( arc_strong [i] r ) 1 `the shares left` )
    ^ 0
}
