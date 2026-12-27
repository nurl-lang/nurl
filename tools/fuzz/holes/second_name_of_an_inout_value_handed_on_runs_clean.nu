// second_name_of_an_inout_value_handed_on_runs_clean: an `inout` parameter with no copy, or a join of two, given a second name and handed to a function that keeps it, a Vec, an `=` or a `^`, on some runs or all.
// Guard for AGORA-1868: on the runs that did not hand it on, the caller took its value for gone, and it leaked.
// map: §7.6 | A2 | runs-clean | - | an inout value handed on by a second name, or out of a join of two, is gone from its place on the runs that hand it on and on no other: each value is released once
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String t }

// (A panic in this one would hide the rest: it only counts.)
% Drop H { @ drop H h → v { = g_gone + g_gone 1 } }

: B { String k i z }

: C { H k i z }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ mh i n → H { = g_made + g_made 1 ^ @ H { n ( mk n ) } }

@ mo i n → ?H { ^ @ ?H { T ( mh n ) } }

@ eo sink ? H x → i { ^ ?? x { T q → . q n F → 0 } }

@ eh sink H x → i { ^ . x n }

// Every value made is released once by now.
@ even s what → v {
    ? != g_made g_gone { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {}
    = g_made 0
    = g_gone 0
}

@ f_r0 b c inout ? H a → i { : ?H z a ? c { ^ ( eo z ) } {} ^ 0 }

@ g_r0 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_r0 c p ) }

@ f_r1 b c inout ? H a → i { : ~ ? H y ( mo 3 ) ? c { : ?H z a = y z } {} ^ ( eo y ) }

@ g_r1 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_r1 c p ) }

@ f_r2 b c inout ? H a → i { ? c { : ?H z a : ( Vec ? H ) v ( vec_new [? H] ) ( vec_push [? H] v z ) ^ ( vec_len [? H] v ) } {} ^ 0 }

@ g_r2 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_r2 c p ) }

@ f_r4 b c inout ? H a → i { ? c { : ?H z a ^ ( eo ? c z ( mo 4 ) ) } {} ^ 0 }

@ g_r4 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_r4 c p ) }

@ f_r6 b c inout ? H a → i { : ~ i k 0 ~ < k 2 { ? c { : ?H z a ( eo z ) = a ( mo + 5 k ) } {} = k + k 1 } ^ k }

@ g_r6 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_r6 c p ) }

@ f_r8 b c inout ? H a → i { : ~ ? H z a = z ( mo 7 ) ? c { = z a } {} ^ ( eo z ) }

@ g_r8 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_r8 c p ) }

@ f_r9 b c inout ? H a → i { ? c { : ?H z a ; { ( nurl_println_int 77 ) } ^ ( eo z ) } {} ^ 0 }

@ g_r9 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_r9 c p ) }

@ ff_ra b c inout ? H a → i { ? c { : ?H z a ^ ( eo z ) } {} ^ 0 }

@ f_ra b c inout ? H a → i { ^ ( ff_ra c a ) }

@ g_ra b c → i { : ~ ? H p ( mo 1 ) ^ ( f_ra c p ) }

: WRC { ? H o i k }

@ f_rc b c inout ? H a → i { ? c { : ?H z a ^ ( eo z ) } {} ^ 0 }

@ g_rc b c → i { : ~ WRC w @ WRC { ( mo 1 ) 5 } ^ ( f_rc c . w o ) }

@ f_rg b c inout ? H a → ( Vec ? H ) { : ?H z a : ( Vec ? H ) v ( vec_new [? H] ) ? c { ( vec_push [? H] v z ) } {} ^ v }

@ g_rg b c → i { : ~ ? H p ( mo 1 ) : ( Vec ? H ) r ( f_rg c p ) ^ ( vec_len [? H] r ) }

@ f_s0 b c inout ? H a inout ? H d → i { ^ ( eo ? c a d ) }

@ g_s0 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_s0 c p r ) }

@ f_s1 b c inout ? H a → i { : ?H l ( mo 3 ) : ?H z ? c a l ^ ( eo z ) }

@ g_s1 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_s1 c p ) }

@ f_s2 b c inout ? H a → i { : ?H z ? c a ( mo 3 ) ^ ( eo z ) }

@ g_s2 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_s2 c p ) }

@ f_s4 b c inout ? H a inout ? H d → i { : ?H z ? c a d ? c { ^ ( eo z ) } {} ^ 0 }

@ g_s4 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_s4 c p r ) }

@ f_s5 b c inout ? H a inout ? H d → i { : ?H z ? c a d : ?H y z ^ ( eo y ) }

@ g_s5 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_s5 c p r ) }

@ f_s6 b c inout ? H a inout ? H d → i { : ~ ? H y ( mo 9 ) = y ? c a d ^ ( eo y ) }

@ g_s6 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_s6 c p r ) }

@ f_s7 b c inout ? H a inout ? H d → ?H { : ?H z ? c a d ^ z }

@ g_s7 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) : ?H o ( f_s7 c p r ) ^ ?? o { T w → . w n F → 0 } }

@ f_s9 b c inout ? H a → i { : ~ ? H y ( mo 3 ) ? c { : ~ ? H z a = z ( mo 6 ) = y z } {} ^ ( eo y ) }

@ g_s9 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_s9 c p ) }

@ f_sa b c inout ? H a → i { : ~ ? H y ( mo 3 ) ? c { : ~ ? H z a = y z = z ( mo 6 ) } {} ^ ( eo y ) }

@ g_sa b c → i { : ~ ? H p ( mo 1 ) ^ ( f_sa c p ) }

@ f_sb b c inout ? H a → i { : ~ ? H y ( mo 3 ) ? c { : ?H z a = y z } {} ^ 4 }

@ g_sb b c → i { : ~ ? H p ( mo 1 ) ^ ( f_sb c p ) }

@ f_sc b c inout ? H a → i { : ~ ? H y ( mo 3 ) ? c { : ?H z a = y z = y ( mo 5 ) } {} ^ ( eo y ) }

@ g_sc b c → i { : ~ ? H p ( mo 1 ) ^ ( f_sc c p ) }

@ e1_sd sink H x → i { ^ . x n }

@ f_sd b c inout H a → i { ? c { : H z a ^ ( e1_sd z ) } {} ^ 0 }

@ g_sd b c → i { : ~ H p ( mh 1 ) ^ ( f_sd c p ) }

@ f_sf b c inout ? H a → i { ? c { : ?H z a ( eo z ) } {} ^ 0 }

@ g_sf b c → i { : ~ ? H p ( mo 1 ) ^ ( f_sf c p ) }

@ es_t0 sink String x → i { ^ ( string_len x ) }

@ f_t0 b c inout String a inout String d → i { ^ ( es_t0 ? c a d ) }

@ g_t0 b c → i { : ~ String p ( mk 1 ) : ~ String r ( mk 2 ) ^ ( f_t0 c p r ) }

@ f_t1 b c inout ? H a inout ? H d → i { ^ ( eo ? c { a } { d } ) }

@ g_t1 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_t1 c p r ) }

@ f_t2 b c inout ? H a inout ? H d → i { ^ ( eo ? c { : ?H a ( mo 4 ) a } d ) }

@ g_t2 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_t2 c p r ) }

@ f_t3 b c inout ? H a inout ? H d → i { ^ ( eo ?? c { T → a F → d } ) }

@ g_t3 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_t3 c p r ) }

@ f_t4 b c inout ? H a inout ? H d → i { : ?H z ?? c { T → a F → d } ^ ( eo z ) }

@ g_t4 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_t4 c p r ) }

@ f_t5 b c inout ? H a inout ? H d → i { ^ ( eo ? c ? ! c d a ( mo 7 ) ) }

@ g_t5 b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_t5 c p r ) }

@ f_t6 b c inout ? H a → i { ^ ( eo ? c a ( mo 7 ) ) }

@ g_t6 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_t6 c p ) }

@ f_t7 b c inout ? H a → i { : ?H l ( mo 3 ) ^ ( eo ? c a l ) }

@ g_t7 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_t7 c p ) }

@ f_t8 b c inout ? H a ? H l → i { ^ ( eo ? c a l ) }

@ g_t8 b c → i { : ~ ? H p ( mo 1 ) : ?H r ( mo 2 ) ^ ( f_t8 c p r ) }

@ f_tb b c inout ? H a inout ? H d → ?H { ^ ? c a d }

@ g_tb b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) : ?H o ( f_tb c p r ) ^ ?? o { T w → . w n F → 0 } }

@ f_tc b c inout ? H a inout ? H d → i { : ( Vec ? H ) v ( vec_new [? H] ) ( vec_push [? H] v ? c a d ) ^ ( vec_len [? H] v ) }

@ g_tc b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_tc c p r ) }

@ f_ti b c inout ? H a inout ? H d → i { ^ ( ff_ti c ? c a d ) }

@ ff_ti b c ? H x → i { ^ ? c ( eo x ) 0 }

@ g_ti b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_ti c p r ) }

@ f_tj b c inout ? H a inout ? H d → i { ( vk_tj ? c a d ) ^ 3 }

@ vk_tj ? H x → i { ^ ?? x { T w → . w n F → 0 } }

@ g_tj b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_tj c p r ) }

@ ev_v0 sink ( Vec H ) x → i { ^ ( vec_len [H] x ) }

@ mv_v0 i n → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mh n ) ) ^ v }

@ f_v0 b c inout ( Vec H ) a inout ( Vec H ) d → i { ^ ( ev_v0 ? c a d ) }

@ g_v0 b c → i { : ~ ( Vec H ) p ( mv_v0 1 ) : ~ ( Vec H ) r ( mv_v0 2 ) ^ ( f_v0 c p r ) }

@ ev_v1 sink ( Vec H ) x → i { ^ ( vec_len [H] x ) }

@ mv_v1 i n → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mh n ) ) ^ v }

@ f_v1 b c inout ( Vec H ) a inout ( Vec H ) d → i { : ( Vec H ) z ? c a d ^ ( ev_v1 z ) }

@ g_v1 b c → i { : ~ ( Vec H ) p ( mv_v1 1 ) : ~ ( Vec H ) r ( mv_v1 2 ) ^ ( f_v1 c p r ) }

@ ev_v2 sink ( Vec H ) x → i { ^ ( vec_len [H] x ) }

@ mv_v2 i n → ( Vec H ) { : ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v ( mh n ) ) ^ v }

@ f_v2 b c inout ( Vec H ) a inout ( Vec H ) d → i { : ~ ( Vec H ) y ( mv_v2 5 ) = y ? c a d ^ ( ev_v2 y ) }

@ g_v2 b c → i { : ~ ( Vec H ) p ( mv_v2 1 ) : ~ ( Vec H ) r ( mv_v2 2 ) ^ ( f_v2 c p r ) }

@ f_v7 b c inout String a inout String d → i { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ? c a d ) ^ ( vec_len [String] v ) }

@ g_v7 b c → i { : ~ String p ( mk 1 ) : ~ String r ( mk 2 ) : i k ( f_v7 c p r ) ^ + k + ( string_len p ) ( string_len r ) }

@ f_v8 b c inout String a inout String d → String { ^ ? c a d }

@ g_v8 b c → i { : ~ String p ( mk 1 ) : ~ String r ( mk 2 ) : String o ( f_v8 c p r ) ^ + ( string_len o ) + ( string_len p ) ( string_len r ) }

@ f_va b c inout ? H a inout ? H d → i { ^ ( eo ? c ? c a d d ) }

@ g_va b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_va c p r ) }

@ f_vc b c inout ? H a inout ? H d → i { ? c { ( eo ? c a d ) = a ( mo 5 ) = d ( mo 6 ) } {} ^ 1 }

@ g_vc b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_vc c p r ) }

@ f_vd b c inout ? H a inout ? H d → i { : ?H z ? c a d ? c { = a ( mo 5 ) } {} ^ 1 }

@ g_vd b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_vd c p r ) }

@ f_ve b c inout ? H a inout ? H d → i { : ~ ? H y a : ~ i n 0 ~ < n 2 { = y ? == n 0 a d = n + n 1 } ^ ( eo y ) }

@ g_ve b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_ve c p r ) }

@ f_vg [T] b c inout ? T a inout ? T d → i { : ( Vec ? T ) v ( vec_new [? T] ) : ?T z ? c d a ( vec_push [? T] v z ) ^ ( vec_len [? T] v ) }

@ g_vg b c → i { : ~ ? H p ( mo 1 ) : ~ ? H r ( mo 2 ) ^ ( f_vg [H] c p r ) }

@ f_b1 b c inout ? H a → i { ? c { : ?H z a ^ ( eo z ) } {} ^ 0 }

@ g_b1 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_b1 c p ) }

@ f_b2 b c inout H a → i { ? c { : H z a ^ ( eh z ) } {} ^ 0 }

@ g_b2 b c → i { : ~ H p ( mh 1 ) ^ ( f_b2 c p ) }

@ f_b3 b c inout ? H a → i { ? c { ^ ( eo a ) } {} ^ 0 }

@ g_b3 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_b3 c p ) }

@ f_b4 b c inout ? H a → i { : ?H z a ? c { ^ ( eo z ) } {} ^ 0 }

@ g_b4 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_b4 c p ) }

@ f_b5 b c inout ? H a → i { : ?H z a ^ ( eo z ) }

@ g_b5 b c → i { : ~ ? H p ( mo 1 ) ^ ( f_b5 c p ) }

@ main → i {
    ( nurl_println_int + ( g_r0 T ) ( g_r0 F ) )
    ( even `r0` )
    ( nurl_println_int + ( g_r1 T ) ( g_r1 F ) )
    ( even `r1` )
    ( nurl_println_int + ( g_r2 T ) ( g_r2 F ) )
    ( even `r2` )
    ( nurl_println_int + ( g_r4 T ) ( g_r4 F ) )
    ( even `r4` )
    ( nurl_println_int + ( g_r6 T ) ( g_r6 F ) )
    ( even `r6` )
    ( nurl_println_int + ( g_r8 T ) ( g_r8 F ) )
    ( even `r8` )
    ( nurl_println_int + ( g_r9 T ) ( g_r9 F ) )
    ( even `r9` )
    ( nurl_println_int + ( g_ra T ) ( g_ra F ) )
    ( even `ra` )
    ( nurl_println_int + ( g_rc T ) ( g_rc F ) )
    ( even `rc` )
    ( nurl_println_int + ( g_rg T ) ( g_rg F ) )
    ( even `rg` )
    ( nurl_println_int + ( g_s0 T ) ( g_s0 F ) )
    ( even `s0` )
    ( nurl_println_int + ( g_s1 T ) ( g_s1 F ) )
    ( even `s1` )
    ( nurl_println_int + ( g_s2 T ) ( g_s2 F ) )
    ( even `s2` )
    ( nurl_println_int + ( g_s4 T ) ( g_s4 F ) )
    ( even `s4` )
    ( nurl_println_int + ( g_s5 T ) ( g_s5 F ) )
    ( even `s5` )
    ( nurl_println_int + ( g_s6 T ) ( g_s6 F ) )
    ( even `s6` )
    ( nurl_println_int + ( g_s7 T ) ( g_s7 F ) )
    ( even `s7` )
    ( nurl_println_int + ( g_s9 T ) ( g_s9 F ) )
    ( even `s9` )
    ( nurl_println_int + ( g_sa T ) ( g_sa F ) )
    ( even `sa` )
    ( nurl_println_int + ( g_sb T ) ( g_sb F ) )
    ( even `sb` )
    ( nurl_println_int + ( g_sc T ) ( g_sc F ) )
    ( even `sc` )
    ( nurl_println_int + ( g_sd T ) ( g_sd F ) )
    ( even `sd` )
    ( nurl_println_int + ( g_sf T ) ( g_sf F ) )
    ( even `sf` )
    ( nurl_println_int + ( g_t0 T ) ( g_t0 F ) )
    ( even `t0` )
    ( nurl_println_int + ( g_t1 T ) ( g_t1 F ) )
    ( even `t1` )
    ( nurl_println_int + ( g_t2 T ) ( g_t2 F ) )
    ( even `t2` )
    ( nurl_println_int + ( g_t3 T ) ( g_t3 F ) )
    ( even `t3` )
    ( nurl_println_int + ( g_t4 T ) ( g_t4 F ) )
    ( even `t4` )
    ( nurl_println_int + ( g_t5 T ) ( g_t5 F ) )
    ( even `t5` )
    ( nurl_println_int + ( g_t6 T ) ( g_t6 F ) )
    ( even `t6` )
    ( nurl_println_int + ( g_t7 T ) ( g_t7 F ) )
    ( even `t7` )
    ( nurl_println_int + ( g_t8 T ) ( g_t8 F ) )
    ( even `t8` )
    ( nurl_println_int + ( g_tb T ) ( g_tb F ) )
    ( even `tb` )
    ( nurl_println_int + ( g_tc T ) ( g_tc F ) )
    ( even `tc` )
    ( nurl_println_int + ( g_ti T ) ( g_ti F ) )
    ( even `ti` )
    ( nurl_println_int + ( g_tj T ) ( g_tj F ) )
    ( even `tj` )
    ( nurl_println_int + ( g_v0 T ) ( g_v0 F ) )
    ( even `v0` )
    ( nurl_println_int + ( g_v1 T ) ( g_v1 F ) )
    ( even `v1` )
    ( nurl_println_int + ( g_v2 T ) ( g_v2 F ) )
    ( even `v2` )
    ( nurl_println_int + ( g_v7 T ) ( g_v7 F ) )
    ( even `v7` )
    ( nurl_println_int + ( g_v8 T ) ( g_v8 F ) )
    ( even `v8` )
    ( nurl_println_int + ( g_va T ) ( g_va F ) )
    ( even `va` )
    ( nurl_println_int + ( g_vc T ) ( g_vc F ) )
    ( even `vc` )
    ( nurl_println_int + ( g_vd T ) ( g_vd F ) )
    ( even `vd` )
    ( nurl_println_int + ( g_ve T ) ( g_ve F ) )
    ( even `ve` )
    ( nurl_println_int + ( g_vg T ) ( g_vg F ) )
    ( even `vg` )
    ( nurl_println_int + ( g_b1 T ) ( g_b1 F ) )
    ( even `b1` )
    ( nurl_println_int + ( g_b2 T ) ( g_b2 F ) )
    ( even `b2` )
    ( nurl_println_int + ( g_b3 T ) ( g_b3 F ) )
    ( even `b3` )
    ( nurl_println_int + ( g_b4 T ) ( g_b4 F ) )
    ( even `b4` )
    ( nurl_println_int + ( g_b5 T ) ( g_b5 F ) )
    ( even `b5` )
    ^ 0
}
