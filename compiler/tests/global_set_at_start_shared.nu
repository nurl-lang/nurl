// global_set_at_start_shared.nu — a module global set at start keeps its own
// share of what it holds: handed back, by itself, under a second name, out of a
// block, a join, a call that lends it or a literal, and given to a `sink`, it
// is shared. Each way runs three times: when the global's own share went, the
// second run read freed memory. A local, a parameter or a payload of the same
// name moves as ever. (AGORA-1773)

$ `stdlib/std/arc.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/channel.nu`

: G { ( Arc i ) a i k }

@ make → ( Arc i ) { ^ ( arc_new [i] 7 ) }

: ( Arc i ) g ( make )

@ make_locked → ( Locked i ) { ^ ( locked_new [i] 5 ) }

: ( Locked i ) gl ( make_locked )

@ make_mutex → Mutex { ^ ( mutex_new ) }

: Mutex gm ( make_mutex )

@ make_channel → ( Channel i ) { ^ ( chan_new [i] ) }

: ( Channel i ) gc ( make_channel )

@ use sink ( Arc i ) a → i { ^ ( arc_get [i] a ) }

@ usel sink ( Locked i ) a → i { ^ ( locked_get [i] a ) }

@ usem sink Mutex m → i { ( mutex_lock m ) ( mutex_unlock m ) ^ 1 }

@ usec sink ( Channel i ) c → i { ^ ( chan_len [i] c ) }

@ id ( Arc i ) a → ( Arc i ) { ^ a }

@ lend ( Arc i ) a → i { ^ ( arc_get [i] a ) }

@ ret_r → ( Arc i ) { ^ g }

@ ret → i { : ( Arc i ) a ( ret_r ) ^ ( arc_get [i] a ) }

@ ret_call_r → ( Arc i ) { ^ g }

@ ret_call → i { ^ ( lend ( ret_call_r ) ) }

@ ret_l_r → ( Locked i ) { ^ gl }

@ ret_l → i { : ( Locked i ) a ( ret_l_r ) ^ ( locked_get [i] a ) }

@ ret_m_r → Mutex { ^ gm }

@ ret_m → i { : Mutex a ( ret_m_r ) ^ ( usem a ) }

@ ret_c_r → ( Channel i ) { ^ gc }

@ ret_c → i { : ( Channel i ) a ( ret_c_r ) ^ ( chan_len [i] a ) }

@ sink_a → i { ^ ( use g ) }

@ sink_l → i { ^ ( usel gl ) }

@ sink_m → i { ^ ( usem gm ) }

@ sink_c → i { ^ ( usec gc ) }

@ name → i { : ( Arc i ) h g ^ ( use h ) }

@ name2 → i { : ( Arc i ) h g : ( Arc i ) k h ^ + ( use h ) 0 }

@ name_ret_r → ( Arc i ) { : ( Arc i ) h g ^ h }

@ name_ret → i { : ( Arc i ) a ( name_ret_r ) ^ ( arc_get [i] a ) }

@ join_ret_r b c → ( Arc i ) { ^ ? c g ( make ) }

@ join_ret → i { : ( Arc i ) a ( join_ret_r T ) ^ ( arc_get [i] a ) }

@ join_name_r b c → ( Arc i ) { : ( Arc i ) h ? c g ( make ) ^ h }

@ join_name → i { : ( Arc i ) a ( join_name_r T ) ^ ( arc_get [i] a ) }

@ join_sink → i { : b c > ( lend g ) 0 ^ ( use ? c g ( make ) ) }

@ block_ret_r → ( Arc i ) { ^ { : i k 1 g } }

@ block_ret → i { : ( Arc i ) a ( block_ret_r ) ^ ( arc_get [i] a ) }

@ tail_ret_r → ( Arc i ) { g }

@ tail_ret → i { : ( Arc i ) a ( tail_ret_r ) ^ ( arc_get [i] a ) }

@ lit → i { : G x @ G { g 1 } ^ ( arc_get [i] . x a ) }

@ lit_ret_r → G { ^ @ G { g 1 } }

@ lit_ret → i { : G x ( lit_ret_r ) ^ ( arc_get [i] . x a ) }

@ opt_ret_r → ?( Arc i ) { ^ @ ?( Arc i ) { T g } }

@ opt_ret → i { ^ ?? ( opt_ret_r ) { T a → ( arc_get [i] a ) F → 0 } }

@ idc → i { : ( Arc i ) x ( id g ) ^ ( arc_get [i] x ) }

@ id_ret_r → ( Arc i ) { ^ ( id g ) }

@ id_ret → i { : ( Arc i ) a ( id_ret_r ) ^ ( arc_get [i] a ) }

@ id_sink → i { ^ ( use ( id g ) ) }

@ push → i { : ( Vec ( Arc i ) ) v ( vec_new [( Arc i )] ) ( vec_push [( Arc i )] v g ) ^ ( vec_len [( Arc i )] v ) }

@ clo → i { : ( @ i ) f \ → i { ^ ( arc_get [i] g ) } ^ ( f ) }

@ clo_ret → i { : ( @ ( Arc i ) ) f \ → ( Arc i ) { ^ g } : ( Arc i ) a ( f ) ^ ( arc_get [i] a ) }

@ clo_sink → i { : ( @ i ) f \ → i { ^ ( use g ) } ^ ( f ) }

@ assign → i { : ~ ( Arc i ) h ( make ) = h g ^ ( arc_get [i] h ) }

@ assign_ret_r → ( Arc i ) { : ~ ( Arc i ) h ( make ) = h g ^ h }

@ assign_ret → i { : ( Arc i ) a ( assign_ret_r ) ^ ( arc_get [i] a ) }

@ field → i { : ~ G x @ G { ( make ) 1 } = . x a g ^ ( arc_get [i] . x a ) }

@ thread → i { ?? ( thread_spawn \ → v { : i k ( use g ) } ) { T t → ( thread_join t ) F _ → {} } ^ 1 }

@ match_ret_r i n → ( Arc i ) { ^ ?? n { 1 → g _ → ( make ) } }

@ match_ret → i { : ( Arc i ) a ( match_ret_r 1 ) ^ ( arc_get [i] a ) }

@ b_sink → i { ^ ( use { g } ) }

@ b_sink2 → i { ^ ( use { : i k 1 { g } } ) }

@ b_let → i { : ( Arc i ) h { g } ^ ( use h ) }

@ mut_sink → i { : ~ ( Arc i ) h g ^ ( use h ) }

@ mut_sink2 → i { : ~ ( Arc i ) h g ? > ( lend h ) 9 { = h ( make ) } {} ^ ( use h ) }

@ mut_sink3 → i { : ~ ( Arc i ) h g ? > ( lend h ) 1 { = h ( make ) } {} ^ ( use h ) }

@ j_let → i { : ( Arc i ) h ? > ( lend g ) 1 g g ^ ( use h ) }

@ j_let2 → i { : ( Arc i ) h ? > ( lend g ) 1 g ( make ) ^ ( use h ) }

@ j_let3 → i { : ( Arc i ) h ? > ( lend g ) 9 g ( make ) ^ ( use h ) }

@ j_gg_ret_r b c → ( Arc i ) { ^ ? c g g }

@ j_gg_ret → i { : ( Arc i ) a ( j_gg_ret_r T ) ^ ( arc_get [i] a ) }

@ j_gg_sink → i { ^ ( use ? > ( lend g ) 1 g g ) }

@ j_blk_ret_r b c → ( Arc i ) { ^ ? c { : i z 1 g } { g } }

@ j_blk_ret → i { : ( Arc i ) a ( j_blk_ret_r T ) ^ ( arc_get [i] a ) }

@ tail_id_r → ( Arc i ) { ( id g ) }

@ tail_id → i { : ( Arc i ) a ( tail_id_r ) ^ ( arc_get [i] a ) }

@ idid_ret_r → ( Arc i ) { ^ ( id ( id g ) ) }

@ idid_ret → i { : ( Arc i ) a ( idid_ret_r ) ^ ( arc_get [i] a ) }

@ idname_ret_r → ( Arc i ) { : ( Arc i ) x ( id g ) ^ x }

@ idname_ret → i { : ( Arc i ) a ( idname_ret_r ) ^ ( arc_get [i] a ) }

@ id_name_r → ( Arc i ) { : ( Arc i ) x g ^ ( id x ) }

@ id_name → i { : ( Arc i ) a ( id_name_r ) ^ ( arc_get [i] a ) }

@ idname_sink → i { : ( Arc i ) x ( id g ) ^ ( use x ) }

@ idc2_pick ( Arc i ) a b c → ( Arc i ) { ? c { ^ a } {} ^ ( make ) }

@ idc2_r b c → ( Arc i ) { ^ ( idc2_pick g c ) }

@ idc2 → i { : ( Arc i ) a ( idc2_r T ) : ( Arc i ) z ( idc2_r F ) ^ + ( arc_get [i] a ) ( arc_get [i] z ) }

@ fwd_ret → i { : ( Arc i ) a ( fwd_ret_rr ) ^ ( arc_get [i] a ) }

@ fwd_ret_rr → ( Arc i ) { ^ ( fwd_ret_idl g ) }

@ fwd_ret_idl ( Arc i ) a → ( Arc i ) { ^ a }

@ tail_if_r b c → ( Arc i ) { ? c g ( make ) }

@ tail_if → i { : ( Arc i ) a ( tail_if_r T ) ^ ( arc_get [i] a ) }

@ early_r b c → ( Arc i ) { ? c { ^ g } {} ^ ( make ) }

@ early → i { : ( Arc i ) a ( early_r T ) : ( Arc i ) z ( early_r F ) ^ + ( arc_get [i] a ) ( arc_get [i] z ) }

@ defer_ret_r → ( Arc i ) { ; { ( nurl_print `` ) } ^ g }

@ defer_ret → i { : ( Arc i ) a ( defer_ret_r ) ^ ( arc_get [i] a ) }

@ try_ret_r → !( Arc i ) i { ^ @ !( Arc i ) i { T g } }

@ try_ret_q → !( Arc i ) i { : ( Arc i ) x \ ( try_ret_r ) ^ @ !( Arc i ) i { T x } }

@ try_ret → i { ^ ?? ( try_ret_q ) { T a → ( use a ) F e → e } }

@ gensink_gs [T] sink T x → i { ^ 1 }

@ gensink → i { ^ + ( gensink_gs [( Arc i )] g ) ( lend g ) }

@ genid_gi [T] T x → T { ^ x }

@ genid → i { ^ ( use ( genid_gi [( Arc i )] g ) ) }

@ shadow → i { : ( Arc i ) g ( make ) ^ ( use g ) }

@ shadow_ret_r ( Arc i ) g → ( Arc i ) { ^ g }

@ shadow_ret → i { : ( Arc i ) q ( make ) : ( Arc i ) a ( shadow_ret_r q ) ^ ( arc_get [i] a ) }

@ loop_sink → i { : ~ i s 0 : ~ i k 0 ~ < k 3 { : ( Arc i ) h g = s + s ( use h ) = k + k 1 } ^ s }

@ lit_sink_ug sink G x → i { ^ ( arc_get [i] . x a ) }

@ lit_sink → i { ^ ( lit_sink_ug @ G { g 1 } ) }

@ cap_ret_mk → ( @ ( Arc i ) ) { : ( Arc i ) h g ^ \ → ( Arc i ) { ^ h } }

@ cap_ret → i { : ( @ ( Arc i ) ) f ( cap_ret_mk ) : ( Arc i ) a ( f ) ^ ( arc_get [i] a ) }

@ clo_tail → i { : ( @ ( Arc i ) ) f \ → ( Arc i ) { g } : ( Arc i ) a ( f ) ^ ( arc_get [i] a ) }

@ inferred_keep ( Arc i ) a → i { : G x @ G { a 2 } ^ ( arc_get [i] . x a ) }

@ inferred → i { ^ ( inferred_keep g ) }

@ inferred_h_keep ( Arc i ) a → i { : G x @ G { a 2 } ^ ( arc_get [i] . x a ) }

@ inferred_h → i { : ( Arc i ) h g ^ ( inferred_h_keep h ) }

@ ret_h_blk_r → ( Arc i ) { ^ { : ( Arc i ) h g h } }

@ ret_h_blk → i { : ( Arc i ) a ( ret_h_blk_r ) ^ ( arc_get [i] a ) }

@ clo_arg → i { : ( @ i ( Arc i ) ) f \ ( Arc i ) a → i { ^ ( arc_get [i] a ) } ^ ( f g ) }

@ shadow_sinkp_r sink ( Arc i ) g → ( Arc i ) { ^ g }

@ shadow_sinkp → i { : ( Arc i ) a ( shadow_sinkp_r ( make ) ) ^ ( use a ) }

@ shadow_loc_r → ( Arc i ) { : ( Arc i ) g ( make ) ^ g }

@ shadow_loc → i { : ( Arc i ) a ( shadow_loc_r ) ^ ( use a ) }

@ shadow_clo → i { : ( @ ( Arc i ) ( Arc i ) ) f \ ( Arc i ) g → ( Arc i ) { ^ g } : ( Arc i ) a ( f ( make ) ) ^ ( use a ) }

@ shadow_pay2_o → ?( Arc i ) { ^ @ ?( Arc i ) { T ( make ) } }

@ shadow_pay2_r → ( Arc i ) { ^ ?? ( shadow_pay2_o ) { T g → g F → ( make ) } }

@ shadow_pay2 → i { : ( Arc i ) a ( shadow_pay2_r ) ^ ( use a ) }

@ shadow_pay3_o → ?( Arc i ) { ^ @ ?( Arc i ) { T ( make ) } }

@ shadow_pay3 → i { ^ ?? ( shadow_pay3_o ) { T g → ( use g ) F → 0 } }

@ shadow_loop → i { : ( Vec ( Arc i ) ) v ( vec_new [( Arc i )] ) ( vec_push [( Arc i )] v ( make ) ) : ~ i s 0 ~ g v { = s + s ( lend g ) } ^ s }

@ shadow_cap_mk → ( @ i ) { : ( Arc i ) g ( make ) ^ \ → i { ^ ( lend g ) } }

@ shadow_cap → i { : ( @ i ) f ( shadow_cap_mk ) ^ ( f ) }

@ nested3_r → ( Arc i ) { ^ ( id ( id ( id g ) ) ) }

@ nested3 → i { ^ ( use ( id ( nested3_r ) ) ) }

@ id_h_sink → i { : ( Arc i ) h g ^ ( use ( id h ) ) }

@ vat_r → ( Arc i ) { : ( Vec ( Arc i ) ) v ( vec_new [( Arc i )] ) ( vec_push [( Arc i )] v g ) ^ ( vec_at [( Arc i )] v 0 ) }

@ vat → i { ^ ( use ( vat_r ) ) }

@ q2_r → !( Arc i ) i { ^ @ !( Arc i ) i { T ( id g ) } }

@ q2 → i { ^ ?? ( q2_r ) { T a → ( use a ) F e → e } }

@ strct_mkg → G { ^ @ G { g 1 } }

@ strct → i { : G x ( strct_mkg ) ^ ( use . x a ) }

@ two_u2 sink ( Arc i ) a sink ( Arc i ) b → i { ^ + ( arc_get [i] a ) ( arc_get [i] b ) }

@ two → i { ^ ( two_u2 g g ) }

@ two_h_u2 sink ( Arc i ) a sink ( Arc i ) b → i { ^ + ( arc_get [i] a ) ( arc_get [i] b ) }

@ two_h → i { : ( Arc i ) h g ^ ( two_h_u2 h g ) }

@ h_twice → i { : ( Arc i ) h g : i a ( use h ) ^ + a ( use g ) }

@ idid_h_r → ( Arc i ) { : ( Arc i ) h g ^ ( id ( id h ) ) }

@ idid_h → i { ^ ( use ( idid_h_r ) ) }

@ lit_h_mkg → G { : ( Arc i ) h g ^ @ G { h 1 } }

@ lit_h → i { : G x ( lit_h_mkg ) ^ ( use . x a ) }

@ lit_blk_mkg → G { ^ @ G { { g } 1 } }

@ lit_blk → i { : G x ( lit_blk_mkg ) ^ ( use . x a ) }

@ lit_j_mkg b c → G { ^ @ G { ? c g g 1 } }

@ lit_j → i { : G x ( lit_j_mkg T ) ^ ( use . x a ) }

@ lit_id_mkg → G { ^ @ G { ( id g ) 1 } }

@ lit_id → i { : G x ( lit_id_mkg ) ^ ( use . x a ) }

@ lit_name_mkg → G { : G y @ G { g 1 } ^ y }

@ lit_name → i { : G x ( lit_name_mkg ) ^ ( use . x a ) }

@ lit_tail_mkg → G { @ G { g 1 } }

@ lit_tail → i { : G x ( lit_tail_mkg ) ^ ( use . x a ) }

@ lit_vec_mkv → ( Vec ( Arc i ) ) { : ( Vec ( Arc i ) ) v ( vec_new [( Arc i )] ) ( vec_push [( Arc i )] v g ) : ( Arc i ) h g ( vec_push [( Arc i )] v h ) ^ v }

@ lit_vec → i { : ( Vec ( Arc i ) ) v ( lit_vec_mkv ) ^ ( vec_len [( Arc i )] v ) }

@ opt_h_r → ?( Arc i ) { : ( Arc i ) h g ^ @ ?( Arc i ) { T h } }

@ opt_h → i { ^ ?? ( opt_h_r ) { T a → ( use a ) F → 0 } }

@ opt_let → i { : ?( Arc i ) o @ ?( Arc i ) { T g } ^ ?? o { T a → ( use a ) F → 0 } }

@ clo_lit → i { : ( @ G ) f \ → G { ^ @ G { g 1 } } : G x ( f ) ^ ( use . x a ) }

@ clo_cap_h → i { : ( Arc i ) h g : ( @ ( Arc i ) ) f \ → ( Arc i ) { ^ h } ^ + ( use ( f ) ) ( use ( f ) ) }

@ clo_id → i { : ( @ ( Arc i ) ) f \ → ( Arc i ) { ^ ( id g ) } ^ ( use ( f ) ) }

@ clo_id_t → i { : ( @ ( Arc i ) ) f \ → ( Arc i ) { ( id g ) } ^ ( use ( f ) ) }

@ sto_st inout G x → v { = . x a g }

@ sto → i { : ~ G x @ G { ( make ) 1 } ( sto_st x ) ^ ( use . x a ) }

@ vw_rg → ( Arc i ) { ^ ?? T { T → g F → ( make ) } }

@ vw → i { ^ ( use ( vw_rg ) ) }

@ lit_j2 → i { : b c > ( lend g ) 0 : G x @ G { ? c g g 1 } ^ ( arc_get [i] . x a ) }

@ lit_j3 → i { : b c > ( lend g ) 0 : G x @ G { ? c g ( make ) 1 } ^ ( arc_get [i] . x a ) }

@ lit_j4 → i { : b c > ( lend g ) 9 : G x @ G { ? c g ( make ) 1 } ^ ( arc_get [i] . x a ) }

@ push_j → i { : b c > ( lend g ) 0 : ( Vec ( Arc i ) ) v ( vec_new [( Arc i )] ) ( vec_push [( Arc i )] v ? c g g ) ^ ( vec_len [( Arc i )] v ) }

@ ass_j → i { : b c > ( lend g ) 0 : ~ ( Arc i ) h ( make ) = h ? c g g ^ ( use h ) }

@ fld_j → i { : b c > ( lend g ) 0 : ~ G x @ G { ( make ) 1 } = . x a ? c g g ^ ( use . x a ) }

@ all → v {
    ( nurl_print `ret ` ) ( nurl_println_int ( ret ) )
    ( nurl_print `ret_call ` ) ( nurl_println_int ( ret_call ) )
    ( nurl_print `ret_l ` ) ( nurl_println_int ( ret_l ) )
    ( nurl_print `ret_m ` ) ( nurl_println_int ( ret_m ) )
    ( nurl_print `ret_c ` ) ( nurl_println_int ( ret_c ) )
    ( nurl_print `sink_a ` ) ( nurl_println_int ( sink_a ) )
    ( nurl_print `sink_l ` ) ( nurl_println_int ( sink_l ) )
    ( nurl_print `sink_m ` ) ( nurl_println_int ( sink_m ) )
    ( nurl_print `sink_c ` ) ( nurl_println_int ( sink_c ) )
    ( nurl_print `name ` ) ( nurl_println_int ( name ) )
    ( nurl_print `name2 ` ) ( nurl_println_int ( name2 ) )
    ( nurl_print `name_ret ` ) ( nurl_println_int ( name_ret ) )
    ( nurl_print `join_ret ` ) ( nurl_println_int ( join_ret ) )
    ( nurl_print `join_name ` ) ( nurl_println_int ( join_name ) )
    ( nurl_print `join_sink ` ) ( nurl_println_int ( join_sink ) )
    ( nurl_print `block_ret ` ) ( nurl_println_int ( block_ret ) )
    ( nurl_print `tail_ret ` ) ( nurl_println_int ( tail_ret ) )
    ( nurl_print `lit ` ) ( nurl_println_int ( lit ) )
    ( nurl_print `lit_ret ` ) ( nurl_println_int ( lit_ret ) )
    ( nurl_print `opt_ret ` ) ( nurl_println_int ( opt_ret ) )
    ( nurl_print `idc ` ) ( nurl_println_int ( idc ) )
    ( nurl_print `id_ret ` ) ( nurl_println_int ( id_ret ) )
    ( nurl_print `id_sink ` ) ( nurl_println_int ( id_sink ) )
    ( nurl_print `push ` ) ( nurl_println_int ( push ) )
    ( nurl_print `clo ` ) ( nurl_println_int ( clo ) )
    ( nurl_print `clo_ret ` ) ( nurl_println_int ( clo_ret ) )
    ( nurl_print `clo_sink ` ) ( nurl_println_int ( clo_sink ) )
    ( nurl_print `assign ` ) ( nurl_println_int ( assign ) )
    ( nurl_print `assign_ret ` ) ( nurl_println_int ( assign_ret ) )
    ( nurl_print `field ` ) ( nurl_println_int ( field ) )
    ( nurl_print `thread ` ) ( nurl_println_int ( thread ) )
    ( nurl_print `match_ret ` ) ( nurl_println_int ( match_ret ) )
    ( nurl_print `b_sink ` ) ( nurl_println_int ( b_sink ) )
    ( nurl_print `b_sink2 ` ) ( nurl_println_int ( b_sink2 ) )
    ( nurl_print `b_let ` ) ( nurl_println_int ( b_let ) )
    ( nurl_print `mut_sink ` ) ( nurl_println_int ( mut_sink ) )
    ( nurl_print `mut_sink2 ` ) ( nurl_println_int ( mut_sink2 ) )
    ( nurl_print `mut_sink3 ` ) ( nurl_println_int ( mut_sink3 ) )
    ( nurl_print `j_let ` ) ( nurl_println_int ( j_let ) )
    ( nurl_print `j_let2 ` ) ( nurl_println_int ( j_let2 ) )
    ( nurl_print `j_let3 ` ) ( nurl_println_int ( j_let3 ) )
    ( nurl_print `j_gg_ret ` ) ( nurl_println_int ( j_gg_ret ) )
    ( nurl_print `j_gg_sink ` ) ( nurl_println_int ( j_gg_sink ) )
    ( nurl_print `j_blk_ret ` ) ( nurl_println_int ( j_blk_ret ) )
    ( nurl_print `tail_id ` ) ( nurl_println_int ( tail_id ) )
    ( nurl_print `idid_ret ` ) ( nurl_println_int ( idid_ret ) )
    ( nurl_print `idname_ret ` ) ( nurl_println_int ( idname_ret ) )
    ( nurl_print `id_name ` ) ( nurl_println_int ( id_name ) )
    ( nurl_print `idname_sink ` ) ( nurl_println_int ( idname_sink ) )
    ( nurl_print `idc2 ` ) ( nurl_println_int ( idc2 ) )
    ( nurl_print `fwd_ret ` ) ( nurl_println_int ( fwd_ret ) )
    ( nurl_print `tail_if ` ) ( nurl_println_int ( tail_if ) )
    ( nurl_print `early ` ) ( nurl_println_int ( early ) )
    ( nurl_print `defer_ret ` ) ( nurl_println_int ( defer_ret ) )
    ( nurl_print `try_ret ` ) ( nurl_println_int ( try_ret ) )
    ( nurl_print `gensink ` ) ( nurl_println_int ( gensink ) )
    ( nurl_print `genid ` ) ( nurl_println_int ( genid ) )
    ( nurl_print `shadow ` ) ( nurl_println_int ( shadow ) )
    ( nurl_print `shadow_ret ` ) ( nurl_println_int ( shadow_ret ) )
    ( nurl_print `loop_sink ` ) ( nurl_println_int ( loop_sink ) )
    ( nurl_print `lit_sink ` ) ( nurl_println_int ( lit_sink ) )
    ( nurl_print `cap_ret ` ) ( nurl_println_int ( cap_ret ) )
    ( nurl_print `clo_tail ` ) ( nurl_println_int ( clo_tail ) )
    ( nurl_print `inferred ` ) ( nurl_println_int ( inferred ) )
    ( nurl_print `inferred_h ` ) ( nurl_println_int ( inferred_h ) )
    ( nurl_print `ret_h_blk ` ) ( nurl_println_int ( ret_h_blk ) )
    ( nurl_print `clo_arg ` ) ( nurl_println_int ( clo_arg ) )
    ( nurl_print `shadow_sinkp ` ) ( nurl_println_int ( shadow_sinkp ) )
    ( nurl_print `shadow_loc ` ) ( nurl_println_int ( shadow_loc ) )
    ( nurl_print `shadow_clo ` ) ( nurl_println_int ( shadow_clo ) )
    ( nurl_print `shadow_pay2 ` ) ( nurl_println_int ( shadow_pay2 ) )
    ( nurl_print `shadow_pay3 ` ) ( nurl_println_int ( shadow_pay3 ) )
    ( nurl_print `shadow_loop ` ) ( nurl_println_int ( shadow_loop ) )
    ( nurl_print `shadow_cap ` ) ( nurl_println_int ( shadow_cap ) )
    ( nurl_print `nested3 ` ) ( nurl_println_int ( nested3 ) )
    ( nurl_print `id_h_sink ` ) ( nurl_println_int ( id_h_sink ) )
    ( nurl_print `vat ` ) ( nurl_println_int ( vat ) )
    ( nurl_print `q2 ` ) ( nurl_println_int ( q2 ) )
    ( nurl_print `strct ` ) ( nurl_println_int ( strct ) )
    ( nurl_print `two ` ) ( nurl_println_int ( two ) )
    ( nurl_print `two_h ` ) ( nurl_println_int ( two_h ) )
    ( nurl_print `h_twice ` ) ( nurl_println_int ( h_twice ) )
    ( nurl_print `idid_h ` ) ( nurl_println_int ( idid_h ) )
    ( nurl_print `lit_h ` ) ( nurl_println_int ( lit_h ) )
    ( nurl_print `lit_blk ` ) ( nurl_println_int ( lit_blk ) )
    ( nurl_print `lit_j ` ) ( nurl_println_int ( lit_j ) )
    ( nurl_print `lit_id ` ) ( nurl_println_int ( lit_id ) )
    ( nurl_print `lit_name ` ) ( nurl_println_int ( lit_name ) )
    ( nurl_print `lit_tail ` ) ( nurl_println_int ( lit_tail ) )
    ( nurl_print `lit_vec ` ) ( nurl_println_int ( lit_vec ) )
    ( nurl_print `opt_h ` ) ( nurl_println_int ( opt_h ) )
    ( nurl_print `opt_let ` ) ( nurl_println_int ( opt_let ) )
    ( nurl_print `clo_lit ` ) ( nurl_println_int ( clo_lit ) )
    ( nurl_print `clo_cap_h ` ) ( nurl_println_int ( clo_cap_h ) )
    ( nurl_print `clo_id ` ) ( nurl_println_int ( clo_id ) )
    ( nurl_print `clo_id_t ` ) ( nurl_println_int ( clo_id_t ) )
    ( nurl_print `sto ` ) ( nurl_println_int ( sto ) )
    ( nurl_print `vw ` ) ( nurl_println_int ( vw ) )
    ( nurl_print `lit_j2 ` ) ( nurl_println_int ( lit_j2 ) )
    ( nurl_print `lit_j3 ` ) ( nurl_println_int ( lit_j3 ) )
    ( nurl_print `lit_j4 ` ) ( nurl_println_int ( lit_j4 ) )
    ( nurl_print `push_j ` ) ( nurl_println_int ( push_j ) )
    ( nurl_print `ass_j ` ) ( nurl_println_int ( ass_j ) )
    ( nurl_print `fld_j ` ) ( nurl_println_int ( fld_j ) )
}

@ again → i {
    : ~ i t 0
    = t + t ( ret )
    = t + t ( ret_call )
    = t + t ( ret_l )
    = t + t ( ret_m )
    = t + t ( ret_c )
    = t + t ( sink_a )
    = t + t ( sink_l )
    = t + t ( sink_m )
    = t + t ( sink_c )
    = t + t ( name )
    = t + t ( name2 )
    = t + t ( name_ret )
    = t + t ( join_ret )
    = t + t ( join_name )
    = t + t ( join_sink )
    = t + t ( block_ret )
    = t + t ( tail_ret )
    = t + t ( lit )
    = t + t ( lit_ret )
    = t + t ( opt_ret )
    = t + t ( idc )
    = t + t ( id_ret )
    = t + t ( id_sink )
    = t + t ( push )
    = t + t ( clo )
    = t + t ( clo_ret )
    = t + t ( clo_sink )
    = t + t ( assign )
    = t + t ( assign_ret )
    = t + t ( field )
    = t + t ( thread )
    = t + t ( match_ret )
    = t + t ( b_sink )
    = t + t ( b_sink2 )
    = t + t ( b_let )
    = t + t ( mut_sink )
    = t + t ( mut_sink2 )
    = t + t ( mut_sink3 )
    = t + t ( j_let )
    = t + t ( j_let2 )
    = t + t ( j_let3 )
    = t + t ( j_gg_ret )
    = t + t ( j_gg_sink )
    = t + t ( j_blk_ret )
    = t + t ( tail_id )
    = t + t ( idid_ret )
    = t + t ( idname_ret )
    = t + t ( id_name )
    = t + t ( idname_sink )
    = t + t ( idc2 )
    = t + t ( fwd_ret )
    = t + t ( tail_if )
    = t + t ( early )
    = t + t ( defer_ret )
    = t + t ( try_ret )
    = t + t ( gensink )
    = t + t ( genid )
    = t + t ( shadow )
    = t + t ( shadow_ret )
    = t + t ( loop_sink )
    = t + t ( lit_sink )
    = t + t ( cap_ret )
    = t + t ( clo_tail )
    = t + t ( inferred )
    = t + t ( inferred_h )
    = t + t ( ret_h_blk )
    = t + t ( clo_arg )
    = t + t ( shadow_sinkp )
    = t + t ( shadow_loc )
    = t + t ( shadow_clo )
    = t + t ( shadow_pay2 )
    = t + t ( shadow_pay3 )
    = t + t ( shadow_loop )
    = t + t ( shadow_cap )
    = t + t ( nested3 )
    = t + t ( id_h_sink )
    = t + t ( vat )
    = t + t ( q2 )
    = t + t ( strct )
    = t + t ( two )
    = t + t ( two_h )
    = t + t ( h_twice )
    = t + t ( idid_h )
    = t + t ( lit_h )
    = t + t ( lit_blk )
    = t + t ( lit_j )
    = t + t ( lit_id )
    = t + t ( lit_name )
    = t + t ( lit_tail )
    = t + t ( lit_vec )
    = t + t ( opt_h )
    = t + t ( opt_let )
    = t + t ( clo_lit )
    = t + t ( clo_cap_h )
    = t + t ( clo_id )
    = t + t ( clo_id_t )
    = t + t ( sto )
    = t + t ( vw )
    = t + t ( lit_j2 )
    = t + t ( lit_j3 )
    = t + t ( lit_j4 )
    = t + t ( push_j )
    = t + t ( ass_j )
    = t + t ( fld_j )
    ^ t
}

@ main → i {
    ( all )
    : i a ( again )
    ( nurl_println_int - ( again ) a )
    ^ 0
}
