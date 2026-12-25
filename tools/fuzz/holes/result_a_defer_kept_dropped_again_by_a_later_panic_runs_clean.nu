// result_a_defer_kept_dropped_again_by_a_later_panic_runs_clean: a value a `;` defer keeps, handed back by `^`, and a panic after the call under the same `recover`; from a loop too, whose defers keep a value a round.
// Closed: on the path that hands a kept binding back its registration for a panic ends with the cleanup (__dret_held_end), and a defer loop registers its list of parked values once, not in every round (__dloop_open). Guards of AGORA-1799.
// main fcc628d8: accepted; the registration named a slot of the frame that had returned, and the panic dropped the caller's value through it (stack-use-after-return in __jdrop_String, __dkdrain).
// map: §7.2 | B | runs-clean | - | AGORA-1799: a value a defer kept and a `^` handed back was destroyed again by the next panic, through a dead frame
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: B { i n }

% Drop B { @ drop B b → v { ? == . b n 1 { ( panic `stop` ) } {} } }

: R { String t i n }

% Drop R { @ drop R r → v { ( nurl_print `drop ` ) ( nurl_println ( string_data . r t ) ) } }

@ text s t → String { ^ ( string_from ( nurl_str_cat t ` text of its own, on the heap` ) ) }

@ mkr s t → R { ^ @ R { ( text t ) 1 } }

@ c_clo_later_f i k → ( @ v ) { ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } : ( @ v ) x \ → v { ( nurl_println_int k ) } ^ x }

@ c_loop_f i k → String { : ~ i j 0 ~ < j 3 { : String x ( text `x` ) ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ? == j k { ^ x } {} = j + j 1 } ^ ( text `none` ) }

@ c_mut_f → String { : ~ String x ( text `x` ) ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ? > ( nurl_argc ) 0 { = x ( text `y` ) } {} ^ x }

@ c_slice_later_f → [String { ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ^ [String | ( text `x` ) ( text `y` )] }

@ c_string_later_f → String { ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } : String x ( text `x` ) ^ x }

@ c_two_f i k → String { : String x ( text `x` ) ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } : String y ( text `y` ) ? > k 0 { ^ x } {} ^ y }

@ k_later_f → R { : R x ( mkr `x` ) ; { ( nurl_println `d` ) } ^ x }

@ k_later_slice_f → [String { : [String x [String | ( text `x` )] ; { ( nurl_println `d` ) } ^ x }

@ p_slice_borrow_ok_f [String xs i k → [String { ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ? > k 0 { ^ xs } {} ^ [String | ( text `n` )] }

@ p_slice_fresh_ok_f [String xs i k → [String { ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ? > k 0 { ^ xs } {} ^ [String | ( text `n` )] }

@ kp_later_f → R { : R x ( mkr `x` ) ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ^ x }

@ kp_later2_f → R { : R x ( mkr `x` ) ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ^ x }
@ kp_later2_g → i { : R z ( mkr `z` ) ? > ( nurl_argc ) 5 { ( panic `z` ) } {} ^ . z n }

@ kp_ok_f → String { : String x ( text `x` ) ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ^ x }

@ kp_string_f → String { : String x ( text `x` ) ; { ? > ( nurl_argc ) 5 { ( panic `z` ) } {} } ^ x }

@ c_clo_later_t → v { ?? ( recover \ → v { : ( @ v ) d ( c_clo_later_f 3 ) ( d ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ c_loop_t → v { ?? ( recover \ → v { : String d ( c_loop_f 1 ) : String e ( c_loop_f 9 ) ( nurl_println ( string_data d ) ) ( nurl_println ( string_data e ) ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ c_mut_t → v { ?? ( recover \ → v { : String d ( c_mut_f ) ( nurl_println ( string_data d ) ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ c_slice_later_t → v { ?? ( recover \ → v { : [String d ( c_slice_later_f ) ( nurl_println_int . d length ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ c_string_later_t → v { ?? ( recover \ → v { { : String d ( c_string_later_f ) ( nurl_println ( string_data d ) ) } : String e ( c_string_later_f ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ c_two_t → v { ?? ( recover \ → v { : String d ( c_two_f 1 ) : String e ( c_two_f 0 ) ( nurl_println ( string_data d ) ) ( nurl_println ( string_data e ) ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ k_later_t → v { ?? ( recover \ → v { : R y ( k_later_f ) ( nurl_println `got it` ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ k_later_slice_t → v { ?? ( recover \ → v { : [String y ( k_later_slice_f ) ( nurl_println `got it` ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ p_slice_borrow_ok_t → v { ?? ( recover \ → v { : [String a [String | ( text `x` )] : [String d ( p_slice_borrow_ok_f a 1 ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ p_slice_fresh_ok_t → v { ?? ( recover \ → v { : [String a [String | ( text `x` )] : [String d ( p_slice_fresh_ok_f a 0 ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ kp_later_t → v { ?? ( recover \ → v { : R y ( kp_later_f ) ( nurl_println `got it` ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ kp_later2_t → v { ?? ( recover \ → v { : R y ( kp_later2_f ) ( nurl_println_int ( kp_later2_g ) ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ kp_ok_t → v { ?? ( recover \ → v { { : String y ( kp_ok_f ) } ( nurl_println `got it` ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ kp_string_t → v { ?? ( recover \ → v { : String y ( kp_string_f ) ( nurl_println `got it` ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ main → i {
    ( c_clo_later_t )
    ( c_loop_t )
    ( c_mut_t )
    ( c_slice_later_t )
    ( c_string_later_t )
    ( c_two_t )
    ( k_later_t )
    ( k_later_slice_t )
    ( p_slice_borrow_ok_t )
    ( p_slice_fresh_ok_t )
    ( kp_later_t )
    ( kp_later2_t )
    ( kp_ok_t )
    ( kp_string_t )
    ^ 0
}
