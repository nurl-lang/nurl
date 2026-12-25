// text_of_a_local_handed_back_by_a_callee_below_runs_clean: `^ ( pick l x k )`, l a local String and pick defined further down: on some runs it hands back l's text, on others its argument or a new string
// Closed (AGORA-1757): the caller is given a copy of what pick lent out of l, whichever of the two is written first, and pick's own string as it is.
// v0.105.0: AddressSanitizer: heap-use-after-free; with pick above, LeakSanitizer.
// map: §7.6 | A2 | runs-clean | - | AGORA-1757: the text of a local, lent back by a callee below
$ `stdlib/core/string.nu`

@ over String t s d i k → s { ? > k 0 { ^ ( string_data t ) } {} ^ ( nurl_str_cat d ` and a long string on the heap` ) }

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ above s x i k → s { : String l ( mk ) ^ ( over l x k ) }

@ below s x i k → s { : String l ( mk ) ^ ( under l x k ) }

@ lent s x i k → s { : String l ( mk ) : s o ( nurl_str_cat x x ) ( part l o k ) }

@ part String t s d i k → s { ? > k 0 { ^ ( string_data t ) } {} ^ d }

@ under String t s d i k → s { ? > k 0 { ^ ( string_data t ) } {} ^ ( nurl_str_cat d ` and a long string on the heap` ) }

@ total i k → i { ^ + + ( nurl_str_len ( above `a` k ) ) ( nurl_str_len ( below `a` k ) ) ( nurl_str_len ( lent `a` k ) ) }

@ main → i {
    ? | != ( total 0 ) 64 != ( total 1 ) 90 { ( nurl_eprintln `probe check failed: another text than the one picked` ) ^ 1 } {}
    ^ 0
}
