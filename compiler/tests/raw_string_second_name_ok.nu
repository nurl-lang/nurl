// raw_string_second_name_ok.nu — second names of raw strings that stay right: a
// `: ~` one is a copy, a slot born from a view points at the literal it is
// given, a view may be read before its text is replaced, and a `sink s` handed
// back by its own name, by a join, a block or a call goes to the caller.
// (AGORA-1771)

$ `stdlib/core/string.nu`

@ id s a → s { ^ a }

@ copied → v { : ~ s x `a` : ~ s y x = x `b` ( nurl_println y ) ( nurl_println x ) }

@ read_before → v { : ~ s x `a` : s y x ( nurl_println y ) = x `b` ( nurl_println x ) }

@ grown → v {
    : ~ s x `a`
    : ~ i k 0
    ~ < k 3 { = x ( nurl_str_cat x `b` ) = k + k 1 }
    ( nurl_println x )
}

@ slot_of_a_view s q → v { : ~ s y q = y `b` : s z y = y `c` ( nurl_println z ) }

@ slot_of_a_join s q b c → v { : ~ s y ? c `a` `b` : s z y = y `c` ( nurl_println z ) }

@ join_copies → v { : ~ s x `a` : i k 1 : s y ? > k 0 x `q` = x `b` ( nurl_println y ) }

@ direct sink s x → s { ^ x }

@ tail sink s x → s { x }

@ block sink s x → s { ^ { x } }

@ by_call sink s x → s { ^ ( id x ) }

@ by_join sink s x → s { ^ ? == ( nurl_str_len x ) 3 x `z` }

@ by_bound_join sink s x → s { : s y ? == ( nurl_str_len x ) 3 x `z` ^ y }

@ by_match sink s x → s { ^ ?? ( nurl_str_len x ) { 3 → x _ → `z` } }

@ by_call_join sink s x → s { ^ ? == ( nurl_str_len x ) 3 ( id x ) `z` }

@ early sink s x → s { ? == ( nurl_str_len x ) 3 { ^ x } {} ^ `z` }

@ copy sink s x → s { : ~ s y x ^ y }

@ all s q → v {
    ( nurl_println ( direct ( nurl_str_cat q `d` ) ) )
    ( nurl_println ( tail ( nurl_str_cat q `t` ) ) )
    ( nurl_println ( block ( nurl_str_cat q `b` ) ) )
    ( nurl_println ( by_call ( nurl_str_cat q `c` ) ) )
    ( nurl_println ( by_join ( nurl_str_cat q `j` ) ) )
    ( nurl_println ( by_bound_join ( nurl_str_cat q `o` ) ) )
    ( nurl_println ( by_match ( nurl_str_cat q `m` ) ) )
    ( nurl_println ( by_call_join ( nurl_str_cat q `k` ) ) )
    ( nurl_println ( early ( nurl_str_cat q `e` ) ) )
    ( nurl_println ( copy ( nurl_str_cat q `y` ) ) )
    ( nurl_println ( direct `lit` ) )
    ( nurl_println ( by_join `lit` ) )
}

@ main → i {
    ( copied )
    ( read_before )
    ( grown )
    ( slot_of_a_view `v` )
    ( slot_of_a_join `v` T )
    ( join_copies )
    ( all `ab` )
    ( all `abc` )
    ^ 0
}
