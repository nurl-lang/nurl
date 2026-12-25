// slice_join_with_a_block_arm_runs_clean: `: [i x ? c { ( mk ) } { a }` and `( ln ? c { : i q 1 ( mk ) } a )`: the block arm's fresh slice is released
// Closed (agora #903): a slice join's fresh arm is the caller's wherever the join lands.
// main 85a31ca: LeakSanitizer reported two slices never released.
// map: §7.6 | A2 | runs-clean | - | agora #903: : [i x ? c { ( mk ) } { a } and ( ln ? c { : i q 1 ( mk ) } a ): the block arm's fresh slice is released
@ mk → [i { ^ [i | 7 8 9] }
@ ln [i a → i { ^ . a length }
@ main → i { : [i a [i | 1 2] : b c T ( nurl_println_int ( ln ? c { : i q 1 ( mk ) } a ) ) : [i x ? c { ( mk ) } { a } ( nurl_println_int . x length ) ^ 0 }
