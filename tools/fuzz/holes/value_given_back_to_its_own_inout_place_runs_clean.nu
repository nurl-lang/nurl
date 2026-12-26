// value_given_back_to_its_own_inout_place_runs_clean: the value of an `inout` place, or of a join that selected it, given back to that place or to another one by the name that holds it: `: ?H x ? c p ( mk 4 )  = p x`.
// Closed: the place was given its own value and the old one, the same, was released; on another run the new one was released twice.
// Every form of the matrix the checker accepts, on each run of its two conditions.
// map: §7.6 | A2 | runs-clean | - | a value given back to the place it was read out of is told by what it is: the place keeps it, and the old value goes only where it is another
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String t }

% Drop H { @ drop H h → v { = g_gone + g_gone 1 } }

: K { i n }

@ lt3 K k → b { ^ < . k n 3 }

@ mh i n → H { = g_made + g_made 1 ^ @ H { n ( string_from `a text long enough for the heap` ) } }

// Every value made is released once when a run is over.
@ sums s what → v {
    ? != g_made g_gone { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {}
    = g_made 0
    = g_gone 0
}

@ see i n → v { ? < n -9 { ( nurl_println_int n ) } {} }

@ mk_OH i n → ?H { ^ @ ?H { T ( mh n ) } }

@ num_OH ? H o → i { ^ ?? o { T h → + . h n ( string_len . h t ) F → -1 } }

@ f_OH_name b c b d inout ? H p inout ? H q → v { : ?H x p = p x }

@ g_OH_name b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_name c d a e ) ( f_OH_name c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_name2 b c b d inout ? H p inout ? H q → v { : ?H x p : ?H z x = p z }

@ g_OH_name2 b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_name2 c d a e ) ( f_OH_name2 c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_join b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) = p x }

@ g_OH_join b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_join c d a e ) ( f_OH_join c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_join_m b c b d inout ? H p inout ? H q → v { : ~ ? H x ? c p ( mk_OH 4 ) = p x }

@ g_OH_join_m b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_join_m c d a e ) ( f_OH_join_m c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_join2 b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) : ?H z x = p z }

@ g_OH_join2 b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_join2 c d a e ) ( f_OH_join2 c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_joinr b c b d inout ? H p inout ? H q → v { : ?H x ? c ( mk_OH 4 ) p = p x }

@ g_OH_joinr b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_joinr c d a e ) ( f_OH_joinr c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_mut b c b d inout ? H p inout ? H q → v { : ~ ? H x ( mk_OH 5 ) ? c { = x p } {} = p x }

@ g_OH_mut b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_mut c d a e ) ( f_OH_mut c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_mutj b c b d inout ? H p inout ? H q → v { : ~ ? H x ( mk_OH 5 ) = x ? c p ( mk_OH 4 ) = p x }

@ g_OH_mutj b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_mutj c d a e ) ( f_OH_mutj c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_jj b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) : ?H z ? d x ( mk_OH 6 ) = p z }

@ g_OH_jj b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_jj c d a e ) ( f_OH_jj c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_loc b c b d inout ? H p inout ? H q → v { : ?H y ( mk_OH 7 ) : ?H x y = p x }

@ g_OH_loc b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_loc c d a e ) ( f_OH_loc c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_locj b c b d inout ? H p inout ? H q → v { : ?H y ( mk_OH 7 ) : ?H x ? c p y = p x }

@ g_OH_locj b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_locj c d a e ) ( f_OH_locj c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_locjj b c b d inout ? H p inout ? H q → v { : ?H y ( mk_OH 7 ) : ?H x ? c y ? d p ( mk_OH 8 ) = p x }

@ g_OH_locjj b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_locjj c d a e ) ( f_OH_locjj c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_after_n b c b d inout ? H p inout ? H q → v { : ?H x p = p x ( see ( num_OH x ) ) }

@ g_OH_after_n b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_after_n c d a e ) ( f_OH_after_n c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_twice b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) = p x = p ( mk_OH 9 ) }

@ g_OH_twice b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_twice c d a e ) ( f_OH_twice c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_loop b c b d inout ? H p inout ? H q → v { : ~ K k @ K { 0 } ~ ( lt3 k ) { : ?H x ? c p ( mk_OH 4 ) = p x = . k n + . k n 1 } }

@ g_OH_loop b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_loop c d a e ) ( f_OH_loop c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_other_first b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) = p ( mk_OH 9 ) }

@ g_OH_other_first b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_other_first c d a e ) ( f_OH_other_first c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_clo b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) ? d { = p x } {} }

@ g_OH_clo b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_clo c d a e ) ( f_OH_clo c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_cap_like b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) ? d { = p x } { = p ( mk_OH 3 ) } }

@ g_OH_cap_like b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_cap_like c d a e ) ( f_OH_cap_like c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_blk b c b d inout ? H p inout ? H q → v { : ?H x { ? c p ( mk_OH 4 ) } = p x }

@ g_OH_blk b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_blk c d a e ) ( f_OH_blk c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_namem b c b d inout ? H p inout ? H q → v { : ~ ? H x p ? c { = x ( mk_OH 4 ) } {} = p x }

@ g_OH_namem b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_namem c d a e ) ( f_OH_namem c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_namem2 b c b d inout ? H p inout ? H q → v { : ~ ? H x p ? c { = x ( mk_OH 4 ) } { = p ( mk_OH 3 ) = x ( mk_OH 8 ) } = p x }

@ g_OH_namem2 b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_namem2 c d a e ) ( f_OH_namem2 c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_yname b c b d inout ? H p inout ? H q → v { : ?H y ( mk_OH 7 ) : ~ ? H x p ? c { = x y } {} = p x }

@ g_OH_yname b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_yname c d a e ) ( f_OH_yname c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ f_OH_two b c b d inout ? H p inout ? H q → v { : ?H x ? c p ( mk_OH 4 ) = p x : ?H z ? d p ( mk_OH 6 ) = p z }

@ g_OH_two b c b d → v { : ~ ? H a ( mk_OH 1 ) : ~ ? H e ( mk_OH 2 ) ( f_OH_two c d a e ) ( f_OH_two c d a e ) ( see + ( num_OH a ) ( num_OH e ) ) }

@ mk_H i n → H { ^ ( mh n ) }

@ num_H H h → i { ^ + . h n ( string_len . h t ) }

@ f_H_name b c b d inout H p inout H q → v { : H x p = p x }

@ g_H_name b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_name c d a e ) ( f_H_name c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_name2 b c b d inout H p inout H q → v { : H x p : H z x = p z }

@ g_H_name2 b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_name2 c d a e ) ( f_H_name2 c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_join_m b c b d inout H p inout H q → v { : ~ H x ? c p ( mk_H 4 ) = p x }

@ g_H_join_m b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_join_m c d a e ) ( f_H_join_m c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_mut b c b d inout H p inout H q → v { : ~ H x ( mk_H 5 ) ? c { = x p } {} = p x }

@ g_H_mut b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_mut c d a e ) ( f_H_mut c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_mutj b c b d inout H p inout H q → v { : ~ H x ( mk_H 5 ) = x ? c p ( mk_H 4 ) = p x }

@ g_H_mutj b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_mutj c d a e ) ( f_H_mutj c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_jj b c b d inout H p inout H q → v { : H x ? c p ( mk_H 4 ) : H z ? d x ( mk_H 6 ) = p z }

@ g_H_jj b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_jj c d a e ) ( f_H_jj c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_loc b c b d inout H p inout H q → v { : H y ( mk_H 7 ) : H x y = p x }

@ g_H_loc b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_loc c d a e ) ( f_H_loc c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_after_n b c b d inout H p inout H q → v { : H x p = p x ( see ( num_H x ) ) }

@ g_H_after_n b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_after_n c d a e ) ( f_H_after_n c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_other_first b c b d inout H p inout H q → v { : H x ? c p ( mk_H 4 ) = p ( mk_H 9 ) }

@ g_H_other_first b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_other_first c d a e ) ( f_H_other_first c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_namem b c b d inout H p inout H q → v { : ~ H x p ? c { = x ( mk_H 4 ) } {} = p x }

@ g_H_namem b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_namem c d a e ) ( f_H_namem c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_namem2 b c b d inout H p inout H q → v { : ~ H x p ? c { = x ( mk_H 4 ) } { = p ( mk_H 3 ) = x ( mk_H 8 ) } = p x }

@ g_H_namem2 b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_namem2 c d a e ) ( f_H_namem2 c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ f_H_yname b c b d inout H p inout H q → v { : H y ( mk_H 7 ) : ~ H x p ? c { = x y } {} = p x }

@ g_H_yname b c b d → v { : ~ H a ( mk_H 1 ) : ~ H e ( mk_H 2 ) ( f_H_yname c d a e ) ( f_H_yname c d a e ) ( see + ( num_H a ) ( num_H e ) ) }

@ mk_VH i n → ( Vec H ) { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mh n ) ) ^ v }

@ num_VH ( Vec H ) v → i { ^ ( vec_len [H] v ) }

@ f_VH_name b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x p = p x }

@ g_VH_name b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_name c d a e ) ( f_VH_name c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_name2 b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x p : ( Vec H ) z x = p z }

@ g_VH_name2 b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_name2 c d a e ) ( f_VH_name2 c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_join b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) = p x }

@ g_VH_join b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_join c d a e ) ( f_VH_join c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_join_m b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ~ ( Vec H ) x ? c p ( mk_VH 4 ) = p x }

@ g_VH_join_m b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_join_m c d a e ) ( f_VH_join_m c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_join2 b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) : ( Vec H ) z x = p z }

@ g_VH_join2 b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_join2 c d a e ) ( f_VH_join2 c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_joinr b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c ( mk_VH 4 ) p = p x }

@ g_VH_joinr b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_joinr c d a e ) ( f_VH_joinr c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_mut b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ~ ( Vec H ) x ( mk_VH 5 ) ? c { = x p } {} = p x }

@ g_VH_mut b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_mut c d a e ) ( f_VH_mut c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_mutj b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ~ ( Vec H ) x ( mk_VH 5 ) = x ? c p ( mk_VH 4 ) = p x }

@ g_VH_mutj b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_mutj c d a e ) ( f_VH_mutj c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_jj b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) : ( Vec H ) z ? d x ( mk_VH 6 ) = p z }

@ g_VH_jj b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_jj c d a e ) ( f_VH_jj c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_loc b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) y ( mk_VH 7 ) : ( Vec H ) x y = p x }

@ g_VH_loc b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_loc c d a e ) ( f_VH_loc c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_locj b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) y ( mk_VH 7 ) : ( Vec H ) x ? c p y = p x }

@ g_VH_locj b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_locj c d a e ) ( f_VH_locj c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_locjj b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) y ( mk_VH 7 ) : ( Vec H ) x ? c y ? d p ( mk_VH 8 ) = p x }

@ g_VH_locjj b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_locjj c d a e ) ( f_VH_locjj c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_after_n b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x p = p x ( see ( num_VH x ) ) }

@ g_VH_after_n b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_after_n c d a e ) ( f_VH_after_n c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_twice b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) = p x = p ( mk_VH 9 ) }

@ g_VH_twice b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_twice c d a e ) ( f_VH_twice c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_loop b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ~ K k @ K { 0 } ~ ( lt3 k ) { : ( Vec H ) x ? c p ( mk_VH 4 ) = p x = . k n + . k n 1 } }

@ g_VH_loop b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_loop c d a e ) ( f_VH_loop c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_other_first b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) = p ( mk_VH 9 ) }

@ g_VH_other_first b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_other_first c d a e ) ( f_VH_other_first c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_clo b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) ? d { = p x } {} }

@ g_VH_clo b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_clo c d a e ) ( f_VH_clo c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_cap_like b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) ? d { = p x } { = p ( mk_VH 3 ) } }

@ g_VH_cap_like b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_cap_like c d a e ) ( f_VH_cap_like c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_blk b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x { ? c p ( mk_VH 4 ) } = p x }

@ g_VH_blk b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_blk c d a e ) ( f_VH_blk c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_namem b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ~ ( Vec H ) x p ? c { = x ( mk_VH 4 ) } {} = p x }

@ g_VH_namem b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_namem c d a e ) ( f_VH_namem c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_namem2 b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ~ ( Vec H ) x p ? c { = x ( mk_VH 4 ) } { = p ( mk_VH 3 ) = x ( mk_VH 8 ) } = p x }

@ g_VH_namem2 b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_namem2 c d a e ) ( f_VH_namem2 c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_yname b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) y ( mk_VH 7 ) : ~ ( Vec H ) x p ? c { = x y } {} = p x }

@ g_VH_yname b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_yname c d a e ) ( f_VH_yname c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ f_VH_two b c b d inout ( Vec H ) p inout ( Vec H ) q → v { : ( Vec H ) x ? c p ( mk_VH 4 ) = p x : ( Vec H ) z ? d p ( mk_VH 6 ) = p z }

@ g_VH_two b c b d → v { : ~ ( Vec H ) a ( mk_VH 1 ) : ~ ( Vec H ) e ( mk_VH 2 ) ( f_VH_two c d a e ) ( f_VH_two c d a e ) ( see + ( num_VH a ) ( num_VH e ) ) }

@ main → i {
    { ( g_OH_name F F ) ( g_OH_name F T ) ( g_OH_name T F ) ( g_OH_name T T ) } ( sums `OH_name` )
    { ( g_OH_name2 F F ) ( g_OH_name2 F T ) ( g_OH_name2 T F ) ( g_OH_name2 T T ) } ( sums `OH_name2` )
    { ( g_OH_join F F ) ( g_OH_join F T ) ( g_OH_join T F ) ( g_OH_join T T ) } ( sums `OH_join` )
    { ( g_OH_join_m F F ) ( g_OH_join_m F T ) ( g_OH_join_m T F ) ( g_OH_join_m T T ) } ( sums `OH_join_m` )
    { ( g_OH_join2 F F ) ( g_OH_join2 F T ) ( g_OH_join2 T F ) ( g_OH_join2 T T ) } ( sums `OH_join2` )
    { ( g_OH_joinr F F ) ( g_OH_joinr F T ) ( g_OH_joinr T F ) ( g_OH_joinr T T ) } ( sums `OH_joinr` )
    { ( g_OH_mut F F ) ( g_OH_mut F T ) ( g_OH_mut T F ) ( g_OH_mut T T ) } ( sums `OH_mut` )
    { ( g_OH_mutj F F ) ( g_OH_mutj F T ) ( g_OH_mutj T F ) ( g_OH_mutj T T ) } ( sums `OH_mutj` )
    { ( g_OH_jj F F ) ( g_OH_jj F T ) ( g_OH_jj T F ) ( g_OH_jj T T ) } ( sums `OH_jj` )
    { ( g_OH_loc F F ) ( g_OH_loc F T ) ( g_OH_loc T F ) ( g_OH_loc T T ) } ( sums `OH_loc` )
    { ( g_OH_locj F F ) ( g_OH_locj F T ) ( g_OH_locj T F ) ( g_OH_locj T T ) } ( sums `OH_locj` )
    { ( g_OH_locjj F F ) ( g_OH_locjj F T ) ( g_OH_locjj T F ) ( g_OH_locjj T T ) } ( sums `OH_locjj` )
    { ( g_OH_after_n F F ) ( g_OH_after_n F T ) ( g_OH_after_n T F ) ( g_OH_after_n T T ) } ( sums `OH_after_n` )
    { ( g_OH_twice F F ) ( g_OH_twice F T ) ( g_OH_twice T F ) ( g_OH_twice T T ) } ( sums `OH_twice` )
    { ( g_OH_loop F F ) ( g_OH_loop F T ) ( g_OH_loop T F ) ( g_OH_loop T T ) } ( sums `OH_loop` )
    { ( g_OH_other_first F F ) ( g_OH_other_first F T ) ( g_OH_other_first T F ) ( g_OH_other_first T T ) } ( sums `OH_other_first` )
    { ( g_OH_clo F F ) ( g_OH_clo F T ) ( g_OH_clo T F ) ( g_OH_clo T T ) } ( sums `OH_clo` )
    { ( g_OH_cap_like F F ) ( g_OH_cap_like F T ) ( g_OH_cap_like T F ) ( g_OH_cap_like T T ) } ( sums `OH_cap_like` )
    { ( g_OH_blk F F ) ( g_OH_blk F T ) ( g_OH_blk T F ) ( g_OH_blk T T ) } ( sums `OH_blk` )
    { ( g_OH_namem F F ) ( g_OH_namem F T ) ( g_OH_namem T F ) ( g_OH_namem T T ) } ( sums `OH_namem` )
    { ( g_OH_namem2 F F ) ( g_OH_namem2 F T ) ( g_OH_namem2 T F ) ( g_OH_namem2 T T ) } ( sums `OH_namem2` )
    { ( g_OH_yname F F ) ( g_OH_yname F T ) ( g_OH_yname T F ) ( g_OH_yname T T ) } ( sums `OH_yname` )
    { ( g_OH_two F F ) ( g_OH_two F T ) ( g_OH_two T F ) ( g_OH_two T T ) } ( sums `OH_two` )
    { ( g_H_name F F ) ( g_H_name F T ) ( g_H_name T F ) ( g_H_name T T ) } ( sums `H_name` )
    { ( g_H_name2 F F ) ( g_H_name2 F T ) ( g_H_name2 T F ) ( g_H_name2 T T ) } ( sums `H_name2` )
    { ( g_H_join_m F F ) ( g_H_join_m F T ) ( g_H_join_m T F ) ( g_H_join_m T T ) } ( sums `H_join_m` )
    { ( g_H_mut F F ) ( g_H_mut F T ) ( g_H_mut T F ) ( g_H_mut T T ) } ( sums `H_mut` )
    { ( g_H_mutj F F ) ( g_H_mutj F T ) ( g_H_mutj T F ) ( g_H_mutj T T ) } ( sums `H_mutj` )
    { ( g_H_jj F F ) ( g_H_jj F T ) ( g_H_jj T F ) ( g_H_jj T T ) } ( sums `H_jj` )
    { ( g_H_loc F F ) ( g_H_loc F T ) ( g_H_loc T F ) ( g_H_loc T T ) } ( sums `H_loc` )
    { ( g_H_after_n F F ) ( g_H_after_n F T ) ( g_H_after_n T F ) ( g_H_after_n T T ) } ( sums `H_after_n` )
    { ( g_H_other_first F F ) ( g_H_other_first F T ) ( g_H_other_first T F ) ( g_H_other_first T T ) } ( sums `H_other_first` )
    { ( g_H_namem F F ) ( g_H_namem F T ) ( g_H_namem T F ) ( g_H_namem T T ) } ( sums `H_namem` )
    { ( g_H_namem2 F F ) ( g_H_namem2 F T ) ( g_H_namem2 T F ) ( g_H_namem2 T T ) } ( sums `H_namem2` )
    { ( g_H_yname F F ) ( g_H_yname F T ) ( g_H_yname T F ) ( g_H_yname T T ) } ( sums `H_yname` )
    { ( g_VH_name F F ) ( g_VH_name F T ) ( g_VH_name T F ) ( g_VH_name T T ) } ( sums `VH_name` )
    { ( g_VH_name2 F F ) ( g_VH_name2 F T ) ( g_VH_name2 T F ) ( g_VH_name2 T T ) } ( sums `VH_name2` )
    { ( g_VH_join F F ) ( g_VH_join F T ) ( g_VH_join T F ) ( g_VH_join T T ) } ( sums `VH_join` )
    { ( g_VH_join_m F F ) ( g_VH_join_m F T ) ( g_VH_join_m T F ) ( g_VH_join_m T T ) } ( sums `VH_join_m` )
    { ( g_VH_join2 F F ) ( g_VH_join2 F T ) ( g_VH_join2 T F ) ( g_VH_join2 T T ) } ( sums `VH_join2` )
    { ( g_VH_joinr F F ) ( g_VH_joinr F T ) ( g_VH_joinr T F ) ( g_VH_joinr T T ) } ( sums `VH_joinr` )
    { ( g_VH_mut F F ) ( g_VH_mut F T ) ( g_VH_mut T F ) ( g_VH_mut T T ) } ( sums `VH_mut` )
    { ( g_VH_mutj F F ) ( g_VH_mutj F T ) ( g_VH_mutj T F ) ( g_VH_mutj T T ) } ( sums `VH_mutj` )
    { ( g_VH_jj F F ) ( g_VH_jj F T ) ( g_VH_jj T F ) ( g_VH_jj T T ) } ( sums `VH_jj` )
    { ( g_VH_loc F F ) ( g_VH_loc F T ) ( g_VH_loc T F ) ( g_VH_loc T T ) } ( sums `VH_loc` )
    { ( g_VH_locj F F ) ( g_VH_locj F T ) ( g_VH_locj T F ) ( g_VH_locj T T ) } ( sums `VH_locj` )
    { ( g_VH_locjj F F ) ( g_VH_locjj F T ) ( g_VH_locjj T F ) ( g_VH_locjj T T ) } ( sums `VH_locjj` )
    { ( g_VH_after_n F F ) ( g_VH_after_n F T ) ( g_VH_after_n T F ) ( g_VH_after_n T T ) } ( sums `VH_after_n` )
    { ( g_VH_twice F F ) ( g_VH_twice F T ) ( g_VH_twice T F ) ( g_VH_twice T T ) } ( sums `VH_twice` )
    { ( g_VH_loop F F ) ( g_VH_loop F T ) ( g_VH_loop T F ) ( g_VH_loop T T ) } ( sums `VH_loop` )
    { ( g_VH_other_first F F ) ( g_VH_other_first F T ) ( g_VH_other_first T F ) ( g_VH_other_first T T ) } ( sums `VH_other_first` )
    { ( g_VH_clo F F ) ( g_VH_clo F T ) ( g_VH_clo T F ) ( g_VH_clo T T ) } ( sums `VH_clo` )
    { ( g_VH_cap_like F F ) ( g_VH_cap_like F T ) ( g_VH_cap_like T F ) ( g_VH_cap_like T T ) } ( sums `VH_cap_like` )
    { ( g_VH_blk F F ) ( g_VH_blk F T ) ( g_VH_blk T F ) ( g_VH_blk T T ) } ( sums `VH_blk` )
    { ( g_VH_namem F F ) ( g_VH_namem F T ) ( g_VH_namem T F ) ( g_VH_namem T T ) } ( sums `VH_namem` )
    { ( g_VH_namem2 F F ) ( g_VH_namem2 F T ) ( g_VH_namem2 T F ) ( g_VH_namem2 T T ) } ( sums `VH_namem2` )
    { ( g_VH_yname F F ) ( g_VH_yname F T ) ( g_VH_yname T F ) ( g_VH_yname T T ) } ( sums `VH_yname` )
    { ( g_VH_two F F ) ( g_VH_two F T ) ( g_VH_two T F ) ( g_VH_two T T ) } ( sums `VH_two` )
    ^ 0
}
