// slice_literal_handed_straight_to_a_call_is_released_runs_clean: `( f 0 [i | 1 2 3] )` to a function that reads it, one that hands it back, one that hands back one of two, a closure, one defined below, one that panics, and a slice of Strings
// Closed (agora #1616): a slice literal is a temporary of the call it is written in, as the slice a call makes is; the caller releases it after the call unless the callee took it over or handed it back.
// main e08a59649: LeakSanitizer: every literal's buffer leaked, and the Strings in it.
// map: §2.1 | A2 | runs-clean | - | agora #1616: a slice literal as an argument
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ sum i from [i xs → i { : ~ i t from ~ x xs { = t + t x } ^ t }

@ same i z [i xs → [i { ^ xs }

@ pick b c [i xs [i ys → [i { ? c { ^ xs } {} ^ ys }

@ boom i z [i xs → i { ? > . xs 0 0 { ( nurl_panic `boom` ) } {} ^ z }

@ words i z [String xs → i { : ~ i n z ~ x xs { = n + n ( string_len x ) } ^ n }

@ go b c i n → i {
    : ~ i t ( sum 0 [i | 1 2 n] )
    : [i a ( same 0 [i | n n] )
    : [i d ( pick c [i | 1 1] [i | 2 2] )
    ( pick c [i | 3 3] a )
    : ( @ i i [i ) f \ i z [i xs → i { ^ + z . xs 0 }
    = t + t ( f 1 [i | 5 6] )
    = t + t ( below 1 [i | 7 8] )
    = t + t ( words 0 [String | ( string_from `one on the heap` ) ( string_from `two on the heap` )] )
    ?? ( recover \ → v { : i _z ( boom 0 [i | n] ) } ) { T _ → {} F p → ( panic_info_free p ) }
    : ~ i k 0
    ~ < k 3 { = k + k 1 = t + t ( sum k [i | k k] ) }
    ^ + t + . a 1 . d 0
}

@ below i z [i xs → i { ^ + z . xs 1 }

@ main → i {
    // 3 + 4, 6, 9, 30, three rounds of 3k, a's 4, d's 1 or 2.
    ? | != ( go T 4 ) 75 != ( go F 4 ) 76 { ( nurl_eprintln `probe check failed: a sum is not the literals'` ) ^ 1 } {}
    ^ 0
}
