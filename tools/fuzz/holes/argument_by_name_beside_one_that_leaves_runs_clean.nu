// argument_by_name_beside_one_that_leaves_runs_clean: `( ks b: ( txt ) a: \ ( maybe ) )`, the arguments by name and in another order than the function declares them. Where `maybe` had nothing, the function left with the text made: nobody released it, and its entry in the panic journal stood on when the frame was gone. A closure made there was released by nobody, a way out or not.
// Closed: an argument by name is in hand while the later ones are made, by the rule of a positional one (__hand_arg), and a temporary closure is dropped after the call.
// AGORA-1867. ASan: stack-use-after-return, in v0.105.0 too; LSan: 16 bytes leaked.
// map: §7.6 | B | runs-clean | - | an argument by name, out of its place, beside a later one that leaves the function; a closure literal by name
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Q { String t i n }

@ txt → String { ^ ( string_from `a text long enough for the heap` ) }

@ mq i n → Q { ^ @ Q { ( txt ) n } }

@ mc i z → ( @ i ) { ^ \ → i { ^ z } }

// 0 a value, 1 nothing, 2 a panic.
@ maybe i how → ?i {
    ? == how 2 { ( nurl_panic `maybe` ) } {}
    ? == how 0 { ^ @ ?i { T 1 } } {}
    ^ @ ?i { F }
}

@ ks i a String b → i { ^ + a ( string_len b ) }

@ kq i a Q b → i { ^ + a . b n }

@ kv i a s b → i { ^ + a ( nurl_str_len b ) }

@ kc i a ( @ i ) b → i { ^ + a ( b ) }

@ outer i a i b → i { ^ + a b }

@ text i how → ?i { ^ @ ?i { T ( ks b : ( txt ) a : \ ( maybe how ) ) } }

@ struct_ i how → ?i { ^ @ ?i { T ( kq b : @ Q { ( txt ) 3 } a : \ ( maybe how ) ) } }

@ made i how → ?i { ^ @ ?i { T ( kq b : ( mq 3 ) a : \ ( maybe how ) ) } }

@ raw i how → ?i { ^ @ ?i { T ( kv b : ( nurl_str_cat `ab` ( nurl_str_int 7 ) ) a : \ ( maybe how ) ) } }

@ view i how → ?i { ^ @ ?i { T ( kv b : ( string_data ( txt ) ) a : \ ( maybe how ) ) } }

@ closure i how → ?i { : i z 4 ^ @ ?i { T ( kc b : \ → i { ^ z } a : \ ( maybe how ) ) } }

@ closure_made i how → ?i { ^ @ ?i { T ( kc b : ( mc 4 ) a : \ ( maybe how ) ) } }

// The call by name is over when the way out is taken: what it viewed is released.
@ inner i how → ?i { ^ @ ?i { T ( outer ( kv b : ( string_data ( txt ) ) a : 0 ) \ ( maybe how ) ) } }

@ num ? i x → i { ^ ?? x { T n → n F → -1 } }

@ over i n → i { : String t ( txt ) : Q q ( mq n ) ^ + + ( string_len t ) . q n ? > n 0 ( over - n 1 ) 0 }

@ all i how → i {
    ^ + + + ( num ( text how ) ) ( num ( struct_ how ) ) + ( num ( made how ) ) ( num ( raw how ) )
    + + ( num ( view how ) ) ( num ( closure how ) ) + ( num ( closure_made how ) ) ( num ( inner how ) )
}

@ failed s what i r → i { ( nurl_eprint `probe check failed: ` ) ( nurl_eprintln what ) ^ r }

@ main → i {
    ? != ( all 0 ) + + 32 + 4 4 + 4 + 32 + + 5 5 32 { ^ ( failed `every argument made` 1 ) } {}
    : ~ i r 0
    ?? ( recover \ → v { = r ( all 1 ) = r + r ( over 3 ) ( nurl_panic `after` ) } ) { T u → { ^ ( failed `no panic after the ways out` 2 ) } F e → {} }
    ? != r + -8 + 124 6 { ^ ( failed `a way out taken` 3 ) } {}
    ?? ( recover \ → v { = r ( all 2 ) } ) { T u → { ^ ( failed `no panic in an argument` 4 ) } F e → {} }
    ^ 0
}
