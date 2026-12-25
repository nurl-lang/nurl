// argument_that_leaves_beside_a_view_of_a_temporary_runs_clean: `( rd ( string_data ( txt ) ) \ ( maybe ) )`. Where `maybe` had nothing, the function left with the text in hand: nobody released it (in v0.105.0 too), and once it was journaled for a panic, the entry of a view that is no `s`, `( vec_data ( nums ) )`, stood on when the frame was gone.
// Closed: what an argument views is in hand while the later ones run, as an argument of its own is, and every way out releases it and ends its entry (__hand_viewed).
// AGORA-1867. LSan: 56 bytes leaked.
// map: §7.6 | B | runs-clean | - | a temporary that an argument views, beside a later argument that leaves the function: released by nobody
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

@ nums → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v 41 ) ^ v }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

// 0 a value, 1 nothing, 2 a panic.
@ maybe i how → ?i {
    ? == how 2 { ( nurl_panic `maybe` ) } {}
    ? == how 0 { ^ @ ?i { T 1 } } {}
    ^ @ ?i { F }
}

@ rd s p i n → i { ^ + ( nurl_str_len p ) n }

unsafe @ first * i p i n → i { ^ + . p 0 n }

@ text i how → ?i { ^ @ ?i { T ( rd ( string_data ( txt ) ) \ ( maybe how ) ) } }

unsafe @ data i how → ?i { ^ @ ?i { T ( first ( vec_data [i] ( nums ) ) \ ( maybe how ) ) } }

// Out by a `^`, and by a `break`.
unsafe @ ret i how → i { ^ ( first ( vec_data [i] ( nums ) ) { ? == ?? ( maybe how ) { T n → n F → 0 } 0 { ^ -1 } {} 1 } ) }

unsafe @ brk i how → i {
    : ~ i n 0
    ~ < n 3 { = n + n ( first ( vec_data [i] ( nums ) ) { ? == ?? ( maybe how ) { T k → k F → 0 } 0 { = n 9 break } {} 1 } ) }
    ^ n
}

@ num ? i x → i { ^ ?? x { T n → n F → -1 } }

// Frames of other values, where the ones that were left stood.
@ over i n → i { : ( Vec i ) v ( nums ) : String t ( txt ) ^ + + ( vec_len [i] v ) ( string_len t ) ? > n 0 ( over - n 1 ) 0 }

unsafe @ all i how → i {
    ^ + + ( num ( text how ) ) ( num ( data how ) ) + ( ret how ) ( brk how )
}

@ failed s what i r → i { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) ^ r }

unsafe @ main → i {
    ? != ( all 0 ) + + 32 42 + 42 42 { ^ ( failed `every argument made` 1 ) } {}
    : ~ i r 0
    ?? ( recover \ → v { = r ( all 1 ) = r + r ( over 3 ) ( nurl_panic `after` ) } ) { T u → { ^ ( failed `no panic after the ways out` 2 ) } F e → {} }
    ? != r + + + -1 -1 + -1 9 128 { ^ ( failed `a way out taken` 3 ) } {}
    ?? ( recover \ → v { = r ( all 2 ) } ) { T u → { ^ ( failed `no panic in an argument` 4 ) } F e → {} }
    ^ 0
}
