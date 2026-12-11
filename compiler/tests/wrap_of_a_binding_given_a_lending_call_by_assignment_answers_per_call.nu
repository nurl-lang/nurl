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
// in one arm, from the parameter, and in a loop: every outcome runs clean
// under the sanitizer.

$ `stdlib/core/string.nu`

: R { String b }

@ mk → R { ^ @ R { ( string_from `made by mk, long enough for the heap` ) } }

@ pick R a → R { ^ a }

@ either R a i c → R {
    ? == c 0 { ^ ( mk ) } {}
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

@ wrap_r R a i c i d → ?R {
    : ~ R r ( mk )
    : R s ( either a c )
    ? == d 1 { = r s } {}
    ^ @ ?R { T r }
}

@ len_s ? String u → i {
    ?? u { T x → ^ ( nurl_str_len ( string_data x ) ) F → ^ 0 }
}

@ len_r ? R u → i {
    ?? u { T x → ^ ( nurl_str_len ( string_data . x b ) ) F → ^ 0 }
}

@ main → i {
    : String keep ( string_from `kept by main, long enough for the heap` )
    : R keep_r ( mk )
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
    ( nurl_println ( string_data keep ) )
    ( nurl_println ( string_data . keep_r b ) )
    ^ 0
}
