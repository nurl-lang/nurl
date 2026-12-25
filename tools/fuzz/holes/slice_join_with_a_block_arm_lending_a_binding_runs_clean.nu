// slice_join_with_a_block_arm_lending_a_binding_runs_clean: `? c { a } { ( mk ) }` bound and handed straight to a call: the fresh arm's slice is released, the binding stays its owner's
// Closed (agora #903): a slice join's fresh arm is the caller's wherever the join lands.
// main 85a31ca: LeakSanitizer reported a slice never released.
// map: §7.6 | A2 | runs-clean | - | agora #903: ? c { a } { ( mk ) } bound and handed straight to a call: the fresh arm's slice is released, the binding stays its owner's
@ mk → [i { ^ [i | 7 8 9] }
@ ln [i a → i { ^ . a length }
@ main → i { : [i a [i | 1 2] : b c F : [i a2 [i | 1 2] ( nurl_println_int ( ln ? T { a } { ( mk ) } ) ) ( nurl_println_int . a length ) : [i x ? c { a } { ( mk ) } ( nurl_println_int . x length ) : [i y ? c { ( mk ) } { a2 } ( nurl_println_int . y length ) ^ 0 }
