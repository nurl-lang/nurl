// wrap_of_a_binding_given_a_lending_call_by_assignment_answers_per_call.nu
// — a `: ~` binding made by a call that never lends, given by `=` a value
// that may be the caller's (a binding of a call that hands back its
// argument on some calls, or the parameter itself), and handed back in a
// returned option (AGORA-1234). The binding is a cursor over that value:
// the wrap answers per call, by identity, as `^ r` does. It is lent where
// it holds the caller's value and owned where it holds a fresh one. Taken
// for owned outright, the wrap moved the value out while the function
// answered "lent": the fresh value leaked, and before AGORA-1197's wrap
// fix the caller's was freed under it. String and struct, given always,
// in one arm, from the parameter, and in a loop - handed back before the
// `=` too, on the run after it: the binding's call slot says "lent" from the
// `=` on - and given a fresh value again on a later run, handed back after
// that by its flag, which owns it there: every outcome runs clean under
// the sanitizer. So is a call's per-call result given by `=` and handed
// back before it on the next run, a struct bound from a literal, and a
// call that always lends handing the parameter's value on (AGORA-1238),
// directly or through a binding of it (AGORA-1239).

$ `stdlib/core/string.nu`

: R { String b }

@ mk → R { ^ @ R { ( string_from `made by mk, long enough for the heap` ) } }

@ mk_e → R { ^ @ R { ( string_from `fresh from either, longer than mk's own payload` ) } }

@ pick R a → R { ^ a }

@ either R a i c → R {
    ? == c 0 { ^ ( mk_e ) } {}
    ^ ( pick a )
}

@ pick_s String a → String { ^ a }

@ either_s String a i c → String {
    ? == c 0 { ^ ( string_from `fresh from either_s, long enough for the heap` ) } {}
    ^ ( pick_s a )
}

@ wrap_s String a i c → ?String {
    : ~ String r ( string_from `made in wrap_s, long enough for the heap` )
    : String s ( either_s a c )
    = r s
    ^ @ ?String { T r }
}

@ wrap_s_arm String a i c i d → ?String {
    : ~ String r ( string_from `made in wrap_s_arm, long enough for the heap` )
    : String s ( either_s a c )
    ? == d 1 { = r s } {}
    ^ @ ?String { T r }
}

@ wrap_s_param String a i d → ?String {
    : ~ String r ( string_from `made in wrap_s_param, long enough for the heap` )
    ? == d 1 { = r a } {}
    ^ @ ?String { T r }
}

@ wrap_s_loop String a i n → ?String {
    : ~ String r ( string_from `made in wrap_s_loop, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        : String s ( either_s a % k 2 )
        = r s
        = k + k 1
    }
    ^ @ ?String { T r }
}

@ wrap_s_loop_early String a i n → ?String {
    : ~ String r ( string_from `made in wrap_s_loop_early, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        ? == k 1 { ^ @ ?String { T r } } {}
        = r a
        = k + k 1
    }
    ^ @ ?String { T r }
}

@ ret_s_loop_early String a i n → String {
    : ~ String r ( string_from `made in ret_s_loop_early, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        ? == k 1 { ^ r } {}
        = r a
        = k + k 1
    }
    ^ r
}

@ wrap_s_fresh_after String a i n → ?String {
    : ~ String r ( string_from `made in wrap_s_fresh_after, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        ? == k 2 { ^ @ ?String { T r } } {}
        ? == k 0 { = r a } { = r ( either_s a 0 ) }
        = k + k 1
    }
    ^ @ ?String { T r }
}

@ ret_s_fresh_after String a i n → String {
    : ~ String r ( string_from `made in ret_s_fresh_after, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        ? == k 2 { ^ r } {}
        ? == k 0 { = r a } { = r ( string_from `fresh again in ret_s_fresh_after, long enough` ) }
        = k + k 1
    }
    ^ r
}

// Given a call's per-call result by `=` in the loop, handed back before
// the `=` on the run after it: the binding's slot still says what its
// bind said ("owned"), and the wrap answers by its flag, which the `=` set
// to the call's answer - lent, where the call handed back `a`.
@ wrap_s_loop_call_early String a i n → ?String {
    : ~ String r ( string_from `made in wrap_s_loop_call_early, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        ? == k 1 { ^ @ ?String { T r } } {}
        = r ( either_s a 1 )
        = k + k 1
    }
    ^ @ ?String { T r }
}

// …a fresh result on one run and the caller's on the next, handed back
// on the run after that.
@ wrap_s_loop_call_alt String a i n → ?String {
    : ~ String r ( string_from `made in wrap_s_loop_call_alt, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        ? == k 2 { ^ @ ?String { T r } } {}
        = r ( either_s a % k 2 )
        = k + k 1
    }
    ^ @ ?String { T r }
}

@ wrap_r R a i c i d → ?R {
    : ~ R r ( mk )
    : R s ( either a c )
    ? == d 1 { = r s } {}
    ^ @ ?R { T r }
}

@ len_s ? String u → i {
    ?? u { T x → ^ ( nurl_str_len ( string_data x ) ) F → ^ 0 }
}

// A struct bound from a literal - no call slot, no record of its bind -
// given a call's lend by `=` in an arm: handed back after it, by its flag
// (AGORA-1238).
@ wrap_r_lit R a i c i d → ?R {
    : ~ R r @ R { ( string_from `a literal in wrap_r_lit, for the heap` ) }
    ? == d 1 { = r ( either a c ) } {}
    ^ @ ?R { T r }
}

// …given what a call that always lends hands back: the parameter's value,
// through the call (AGORA-1238).
@ wrap_r_pick R a i d → ?R {
    : ~ R r ( mk )
    ? == d 1 { = r ( pick a ) } {}
    ^ @ ?R { T r }
}

@ wrap_s_pick String a i d → ?String {
    : ~ String r ( string_from `made in wrap_s_pick, long enough for the heap` )
    ? == d 1 { = r ( pick_s a ) } {}
    ^ @ ?String { T r }
}

// …and in a loop, handed back before the `=` on the run after it: the
// parameter itself, and through such a call.
@ wrap_r_lit_loop R a i n i how → ?R {
    : ~ R r @ R { ( string_from `a literal in wrap_r_lit_loop, for the heap` ) }
    : ~ i k 0
    ~ < k n {
        ? == k 1 { ^ @ ?R { T r } } {}
        ? == how 0 { = r a } { = r ( pick a ) }
        = k + k 1
    }
    ^ @ ?R { T r }
}

// …given a binding of such a call, made first (AGORA-1239): that binding
// holds the parameter's value, the owner given it a cursor over the
// parameter - in an arm, and in a loop whose body made the binding.
@ wrap_r_bound_pick R a i d → ?R {
    : ~ R r ( mk )
    : R s ( pick a )
    ? == d 1 { = r s } {}
    ^ @ ?R { T r }
}

@ wrap_s_bound_pick String a i d → ?String {
    : ~ String r ( string_from `made in wrap_s_bound_pick, long enough for the heap` )
    : String s ( pick_s a )
    ? == d 1 { = r s } {}
    ^ @ ?String { T r }
}

@ wrap_r_bound_pick_loop R a i n → ?R {
    : ~ R r @ R { ( string_from `a literal in the loop, for the heap` ) }
    : ~ i k 0
    ~ < k n {
        ? == k 1 { ^ @ ?R { T r } } {}
        : R s ( pick a )
        = r s
        = k + k 1
    }
    ^ @ ?R { T r }
}

@ len_r ? R u → i {
    ?? u { T x → ^ ( nurl_str_len ( string_data . x b ) ) F → ^ 0 }
}

@ main → i {
    : String keep ( string_from `kept by main, long enough for the heap` )
    : R keep_r @ R { ( string_from `kept by main as a struct, long enough for the heap too` ) }
    : ~ i m 0
    ~ < m 4 {
        : i c & m 1
        : i d & >> m 1 1
        ( nurl_println ( nurl_str_cat4 ( nurl_str_int c ) ` ` ( nurl_str_int d ) ( nurl_str_cat4 `: ` ( nurl_str_int ( len_s ( wrap_s keep c ) ) ) ` ` ( nurl_str_cat4 ( nurl_str_int ( len_s ( wrap_s_arm keep c d ) ) ) ` ` ( nurl_str_int ( len_s ( wrap_s_param keep d ) ) ) ( nurl_str_cat ` ` ( nurl_str_int ( len_r ( wrap_r keep_r c d ) ) ) ) ) ) ) )
        = m + m 1
    }
    ( nurl_println ( nurl_str_cat `loop: ` ( nurl_str_int ( len_s ( wrap_s_loop keep 0 ) ) ) ) )
    ( nurl_println ( nurl_str_cat `loop: ` ( nurl_str_int ( len_s ( wrap_s_loop keep 1 ) ) ) ) )
    ( nurl_println ( nurl_str_cat `loop: ` ( nurl_str_int ( len_s ( wrap_s_loop keep 2 ) ) ) ) )
    : ~ i e 0
    ~ < e 3 {
        : String v ( ret_s_loop_early keep e )
        ( nurl_println ( nurl_str_cat4 `early: ` ( nurl_str_int ( len_s ( wrap_s_loop_early keep e ) ) ) ` ` ( nurl_str_int ( nurl_str_len ( string_data v ) ) ) ) )
        = e + e 1
    }
    : ~ i f 0
    ~ < f 4 {
        : String w ( ret_s_fresh_after keep f )
        ( nurl_println ( nurl_str_cat4 `fresh after: ` ( nurl_str_int ( len_s ( wrap_s_fresh_after keep f ) ) ) ` ` ( nurl_str_int ( nurl_str_len ( string_data w ) ) ) ) )
        = f + f 1
    }
    : ~ i g 0
    ~ < g 4 {
        ( nurl_println ( nurl_str_cat4 `call after: ` ( nurl_str_int ( len_s ( wrap_s_loop_call_early keep g ) ) ) ` ` ( nurl_str_int ( len_s ( wrap_s_loop_call_alt keep g ) ) ) ) )
        = g + g 1
    }
    : ~ i h 0
    ~ < h 4 {
        : i c & h 1
        : i d & >> h 1 1
        ( nurl_println ( nurl_str_cat4 ( nurl_str_cat4 `struct ` ( nurl_str_int c ) ` ` ( nurl_str_int d ) ) `: ` ( nurl_str_cat4 ( nurl_str_int ( len_r ( wrap_r_lit keep_r c d ) ) ) ` ` ( nurl_str_int ( len_r ( wrap_r_pick keep_r d ) ) ) ` ` ) ( nurl_str_cat4 ( nurl_str_int ( len_s ( wrap_s_pick keep d ) ) ) ` ` ( nurl_str_int ( len_r ( wrap_r_lit_loop keep_r h 0 ) ) ) ( nurl_str_cat ` ` ( nurl_str_int ( len_r ( wrap_r_lit_loop keep_r h 1 ) ) ) ) ) ) )
        = h + h 1
    }
    : ~ i q 0
    ~ < q 3 {
        ( nurl_println ( nurl_str_cat4 ( nurl_str_cat4 `bound pick ` ( nurl_str_int q ) `: ` ( nurl_str_int ( len_r ( wrap_r_bound_pick keep_r q ) ) ) ) ` ` ( nurl_str_cat4 ( nurl_str_int ( len_s ( wrap_s_bound_pick keep q ) ) ) ` ` ( nurl_str_int ( len_r ( wrap_r_bound_pick_loop keep_r q ) ) ) `` ) `` ) )
        = q + q 1
    }
    ( nurl_println ( string_data keep ) )
    ( nurl_println ( string_data . keep_r b ) )
    ^ 0
}
