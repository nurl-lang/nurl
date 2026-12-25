// result_lost_when_a_defer_or_a_destructor_panics_on_the_way_out_runs_clean: a function whose result is set (a String, a Vec, a slice, a closure, a raw string, an option, a struct, a value with a `% Drop`; a binding, a literal, a call's value, a failing `\`'s error; by `^` and by falling off the end) when a `;` defer, or a local's destructor, panics under `recover`. And `vec_with_cap` of a size that panics.
// Closed: the binding handed back keeps its registration until the cleanup's end (g_ret_hold, __dret_held_end), a result that is no binding's is registered over the locals' drops and the defers, a slice and a closure too (__ret_guard_slice, __ret_guard_clo), and the end of a body is a `^` (gen_ret_term). Guards of AGORA-1776.
// main fcc628d8: accepted, LeakSanitizer reports the result in twenty of the shapes.
// map: §7.2 | B | runs-clean | - | AGORA-1776: a result already set was released by nobody when a defer or a local's destructor panicked on the way out
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: B { i n }

% Drop B { @ drop B b → v { ? == . b n 1 { ( panic `stop` ) } {} } }

: R { String t i n }

% Drop R { @ drop R r → v { ( nurl_print `drop ` ) ( nurl_println ( string_data . r t ) ) } }

@ text s t → String { ^ ( string_from ( nurl_str_cat t ` text of its own, on the heap` ) ) }

@ mkr s t → R { ^ @ R { ( text t ) 1 } }

@ c_clo_env_own_f → String { : B b @ B { 1 } : ( @ i ) c \ → i { ^ . b n } : String x ( text `x` ) ( nurl_println_int ( c ) ) ^ x }

@ c_clo_param_f ( @ v ) c → ( @ v ) { ; { ( panic `stop` ) } ^ c }

@ c_enum_f → ?( Vec String ) { ; { ( panic `stop` ) } : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( text `x` ) ) ^ @ ?( Vec String ) { T v } }

@ c_loop_d_f i k → String { : ~ i j 0 ~ < j 3 { : String x ( text `x` ) ; { ( panic `stop` ) } ? == j k { ^ x } {} = j + j 1 } ^ ( text `none` ) }

@ c_two_d_f i k → String { : String x ( text `x` ) ; { ( panic `stop` ) } : String y ( text `y` ) ? > k 0 { ^ x } {} ^ y }

@ c_two_d1_f i k → String { : String x ( text `x` ) ; { ( panic `stop` ) } : String y ( text `y` ) ? > k 0 { ^ x } {} ^ y }

@ d_before_f → String { : String x ( text `x` ) ; { ( panic `stop` ) } ^ x }

@ d_before_clo_f i k → ( @ v ) { : ( @ v ) x \ → v { ( nurl_println_int k ) } ; { ( panic `stop` ) } ^ x }

@ d_before_slice_f → [String { : [String x [String | ( text `x` )] ; { ( panic `stop` ) } ^ x }

@ d_clo_fresh_f i k → ( @ v ) { ; { ( panic `stop` ) } ^ \ → v { ( nurl_println_int k ) } }

@ d_drop_f → R { ; { ( panic `stop` ) } : R x ( mkr `x` ) ^ x }

@ d_falloff_f → String { ; { ( panic `stop` ) } : String x ( text `x` ) x }

@ d_islice_f → [i { ; { ( panic `stop` ) } : [i x [i | 1 2 3] ^ x }

@ d_opt_f → ?String { ; { ( panic `stop` ) } : ?String x @ ?String { T ( text `x` ) } ^ x }

@ d_raw_f → s { ; { ( panic `stop` ) } : s x ( nurl_str_cat `x` `y` ) ^ x }

@ d_slice_f → [String { ; { ( panic `stop` ) } : [String x [String | ( text `x` ) ( text `y` )] ^ x }

@ d_slice_fresh_f → [String { ; { ( panic `stop` ) } ^ [String | ( text `x` ) ( text `y` )] }

@ d_string_f → String { ; { ( panic `stop` ) } : String x ( text `x` ) ^ x }

: Pair2 { String a s b }
@ d_tuple_f → Pair2 { ; { ( panic `stop` ) } : Pair2 x @ Pair2 { ( text `x` ) `lit` } ^ x }

@ d_vec_f → ( Vec i ) { ; { ( panic `stop` ) } : ( Vec i ) x ( vec_new [i] ) ( vec_push [i] x 1 ) ^ x }

@ f_clo_f i k → ( @ v ) { : B b @ B { 1 } \ → v { ( nurl_println_int k ) } }

@ f_field_f R r → String { : B b @ B { 1 } . r t }

@ f_join_f b c → String { : B b @ B { 1 } ? c { ( text `x` ) } { ( text `y` ) } }

@ f_lit_f → R { : B b @ B { 1 } : String t ( text `x` ) @ R { t 1 } }

@ f_lit_d_f → R { ; { ( panic `stop` ) } : String t ( text `x` ) @ R { t 1 } }

@ f_opt_elem_f ( Vec String ) v → ?String { : B b @ B { 1 } ( vec_get [String] v 0 ) }

@ f_param_f R r → R { : B b @ B { 1 } r }

@ f_param_lit_f String t → R { : B b @ B { 1 } @ R { t 1 } }

@ f_raw_f → s { : B b @ B { 1 } ( nurl_str_cat `x` `y` ) }

@ f_string_f → String { : B b @ B { 1 } ( text `x` ) }

@ f_string_d_f → String { ; { ( panic `stop` ) } ( text `x` ) }

@ l_clo_f i k → ( @ v ) { : B b @ B { 1 } : ( @ v ) x \ → v { ( nurl_println_int k ) } ^ x }

@ l_clo_fresh_f i k → ( @ v ) { : B b @ B { 1 } ^ \ → v { ( nurl_println_int k ) } }

@ l_falloff_f → [String { : B b @ B { 1 } [String | ( text `x` ) ( text `y` )] }

@ l_islice_f → [i { : B b @ B { 1 } ^ [i | 1 2 3] }

@ l_slice_f → [String { : B b @ B { 1 } : [String x [String | ( text `x` )] ^ x }

@ l_slice_fresh_f → [String { : B b @ B { 1 } ^ [String | ( text `x` ) ( text `y` )] }

@ l_string_f → String { : B b @ B { 1 } : String x ( text `x` ) ^ x }

@ m_mixed_f [String xs i k → [String { ? > k 0 { ^ xs } {} ^ [String | ( text `n` )] }

@ p_slice_borrow_f [String xs → [String { ; { ( panic `stop` ) } ^ xs }

@ t_try_bind_g → !i String { ^ @ !i String { F ( text `x` ) } }
@ t_try_bind_h → !i String { ; { ( panic `stop` ) } : !i String r ( t_try_bind_g ) : i z \ r ^ @ !i String { T z } }

@ t_try_d_g → !i String { ^ @ !i String { F ( text `x` ) } }
@ t_try_d_h → !i String { ; { ( panic `stop` ) } : i z \ ( t_try_d_g ) ^ @ !i String { T z } }

@ t_try_l_g → !i String { ^ @ !i String { F ( text `x` ) } }
@ t_try_l_h → !i String { : B b @ B { 1 } : i z \ ( t_try_l_g ) ^ @ !i String { T z } }

@ c_clo_env_own_t → v { ?? ( recover \ → v { : String d ( c_clo_env_own_f ) } ) { T _ → {} F e → {} } }

@ c_clo_param_t → v { ?? ( recover \ → v { : i q 7 : ( @ v ) a \ → v { ( nurl_println_int q ) } : ( @ v ) d ( c_clo_param_f a ) ( d ) } ) { T _ → {} F e → {} } }

@ c_enum_t → v { ?? ( recover \ → v { ?? ( c_enum_f ) { T x → {} F → {} } } ) { T _ → {} F e → {} } }

@ c_loop_d_t → v { ?? ( recover \ → v { : String d ( c_loop_d_f 1 ) } ) { T _ → {} F e → {} } }

@ c_two_d_t → v { ?? ( recover \ → v { : String e ( c_two_d_f 0 ) } ) { T _ → {} F e → {} } }

@ c_two_d1_t → v { ?? ( recover \ → v { : String e ( c_two_d1_f 1 ) } ) { T _ → {} F e → {} } }

@ d_before_t → v { ?? ( recover \ → v { : String d ( d_before_f ) } ) { T _ → {} F e → {} } }

@ d_before_clo_t → v { ?? ( recover \ → v { : ( @ v ) d ( d_before_clo_f 3 ) } ) { T _ → {} F e → {} } }

@ d_before_slice_t → v { ?? ( recover \ → v { : [String d ( d_before_slice_f ) } ) { T _ → {} F e → {} } }

@ d_clo_fresh_t → v { ?? ( recover \ → v { : ( @ v ) d ( d_clo_fresh_f 3 ) } ) { T _ → {} F e → {} } }

@ d_drop_t → v { ?? ( recover \ → v { : R d ( d_drop_f ) } ) { T _ → {} F e → {} } }

@ d_falloff_t → v { ?? ( recover \ → v { : String d ( d_falloff_f ) } ) { T _ → {} F e → {} } }

@ d_islice_t → v { ?? ( recover \ → v { : [i d ( d_islice_f ) } ) { T _ → {} F e → {} } }

@ d_opt_t → v { ?? ( recover \ → v { : ?String d ( d_opt_f ) } ) { T _ → {} F e → {} } }

@ d_raw_t → v { ?? ( recover \ → v { : s d ( d_raw_f ) } ) { T _ → {} F e → {} } }

@ d_slice_t → v { ?? ( recover \ → v { : [String d ( d_slice_f ) } ) { T _ → {} F e → {} } }

@ d_slice_fresh_t → v { ?? ( recover \ → v { : [String d ( d_slice_fresh_f ) } ) { T _ → {} F e → {} } }

@ d_string_t → v { ?? ( recover \ → v { : String d ( d_string_f ) } ) { T _ → {} F e → {} } }

@ d_tuple_t → v { ?? ( recover \ → v { : Pair2 d ( d_tuple_f ) } ) { T _ → {} F e → {} } }

@ d_vec_t → v { ?? ( recover \ → v { : ( Vec i ) d ( d_vec_f ) } ) { T _ → {} F e → {} } }

@ f_clo_t → v { ?? ( recover \ → v { : ( @ v ) d ( f_clo_f 3 ) } ) { T _ → {} F e → {} } }

@ f_field_t → v { ?? ( recover \ → v { : R a ( mkr `x` ) : String d ( f_field_f a ) } ) { T _ → {} F e → {} } }

@ f_join_t → v { ?? ( recover \ → v { : String d ( f_join_f T ) } ) { T _ → {} F e → {} } }

@ f_lit_t → v { ?? ( recover \ → v { : R d ( f_lit_f ) } ) { T _ → {} F e → {} } }

@ f_lit_d_t → v { ?? ( recover \ → v { : R d ( f_lit_d_f ) } ) { T _ → {} F e → {} } }

@ f_opt_elem_t → v { ?? ( recover \ → v { : ( Vec String ) a ( vec_new [String] ) ( vec_push [String] a ( text `x` ) ) ?? ( f_opt_elem_f a ) { T x → {} F → {} } } ) { T _ → {} F e → {} } }

@ f_param_t → v { ?? ( recover \ → v { : R a ( mkr `x` ) : R d ( f_param_f a ) } ) { T _ → {} F e → {} } }

@ f_param_lit_t → v { ?? ( recover \ → v { : String a ( text `x` ) : R d ( f_param_lit_f a ) } ) { T _ → {} F e → {} } }

@ f_raw_t → v { ?? ( recover \ → v { : s d ( f_raw_f ) } ) { T _ → {} F e → {} } }

@ f_string_t → v { ?? ( recover \ → v { : String d ( f_string_f ) } ) { T _ → {} F e → {} } }

@ f_string_d_t → v { ?? ( recover \ → v { : String d ( f_string_d_f ) } ) { T _ → {} F e → {} } }

@ l_clo_t → v { ?? ( recover \ → v { : ( @ v ) d ( l_clo_f 3 ) } ) { T _ → {} F e → {} } }

@ l_clo_fresh_t → v { ?? ( recover \ → v { : ( @ v ) d ( l_clo_fresh_f 3 ) } ) { T _ → {} F e → {} } }

@ l_falloff_t → v { ?? ( recover \ → v { : [String d ( l_falloff_f ) } ) { T _ → {} F e → {} } }

@ l_islice_t → v { ?? ( recover \ → v { : [i d ( l_islice_f ) } ) { T _ → {} F e → {} } }

@ l_slice_t → v { ?? ( recover \ → v { : [String d ( l_slice_f ) } ) { T _ → {} F e → {} } }

@ l_slice_fresh_t → v { ?? ( recover \ → v { : [String d ( l_slice_fresh_f ) } ) { T _ → {} F e → {} } }

@ l_string_t → v { ?? ( recover \ → v { : String d ( l_string_f ) } ) { T _ → {} F e → {} } }

@ m_mixed_t → v { ?? ( recover \ → v { : [String a [String | ( text `x` )] : [String d ( m_mixed_f a 0 ) ( nurl_println_int . d length ) ( panic `later` ) } ) { T _ → {} F e → {} } }

@ p_slice_borrow_t → v { ?? ( recover \ → v { : [String a [String | ( text `x` )] : [String d ( p_slice_borrow_f a ) } ) { T _ → {} F e → {} } }

@ t_try_bind_t → v { ?? ( recover \ → v { ?? ( t_try_bind_h ) { T x → {} F e → {} } } ) { T _ → {} F e → {} } }

@ t_try_d_t → v { ?? ( recover \ → v { ?? ( t_try_d_h ) { T x → {} F e → {} } } ) { T _ → {} F e → {} } }

@ t_try_l_t → v { ?? ( recover \ → v { ?? ( t_try_l_h ) { T x → {} F e → {} } } ) { T _ → {} F e → {} } }

@ vec_cap_t → v { ?? ( recover \ → v { : ( Vec i ) v ( vec_with_cap [i] 4611686018427387904 ) } ) { T _ → {} F e → {} } }

@ main → i {
    ( c_clo_env_own_t )
    ( c_clo_param_t )
    ( c_enum_t )
    ( c_loop_d_t )
    ( c_two_d_t )
    ( c_two_d1_t )
    ( d_before_t )
    ( d_before_clo_t )
    ( d_before_slice_t )
    ( d_clo_fresh_t )
    ( d_drop_t )
    ( d_falloff_t )
    ( d_islice_t )
    ( d_opt_t )
    ( d_raw_t )
    ( d_slice_t )
    ( d_slice_fresh_t )
    ( d_string_t )
    ( d_tuple_t )
    ( d_vec_t )
    ( f_clo_t )
    ( f_field_t )
    ( f_join_t )
    ( f_lit_t )
    ( f_lit_d_t )
    ( f_opt_elem_t )
    ( f_param_t )
    ( f_param_lit_t )
    ( f_raw_t )
    ( f_string_t )
    ( f_string_d_t )
    ( l_clo_t )
    ( l_clo_fresh_t )
    ( l_falloff_t )
    ( l_islice_t )
    ( l_slice_t )
    ( l_slice_fresh_t )
    ( l_string_t )
    ( m_mixed_t )
    ( p_slice_borrow_t )
    ( t_try_bind_t )
    ( t_try_d_t )
    ( t_try_l_t )
    ( vec_cap_t )
    ^ 0
}
