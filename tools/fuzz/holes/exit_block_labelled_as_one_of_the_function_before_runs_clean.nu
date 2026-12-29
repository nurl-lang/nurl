// exit_block_labelled_as_one_of_the_function_before_runs_clean: `before` leaves an arm through an exit block that releases a temporary its value views, and an exit block of `after` has the same label
// Closed: what is kept for an exit block, under its label, goes with the block (mem_arm_exits_emit_match): the labels start again in each function (AGORA-1978).
// main (before this PR): accepted; `after` released what `before` had made, by a register number of `before`: invalid IR, or a use after free where the number fitted.
// map: §7.6 | A1 | runs-clean | - | AGORA-1978: an arm's exit block and the lists another function left under its label
$ `stdlib/core/string.nu`

: W { String t s v }

@ mk i n → W { : String t ( string_from `a text long enough for the heap` ) : s v ( string_data t ) ^ @ W { t v } }

@ pick b c W x → W { ? c { ^ x } {} ^ ( mk 5 ) }

@ before b c → i { ? c { ( pick c ( mk 1 ) ) } {} ^ 0 }

@ after b c W a → i { ? c { ( pick c a ) } {} ^ 0 }

@ main → i {
    : W a ( mk 2 )
    ( nurl_println_int + ( before T ) ( after T a ) )
    ( nurl_println . a v )
    ^ 0
}
