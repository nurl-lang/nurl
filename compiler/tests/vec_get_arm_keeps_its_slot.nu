// A match on a `vec_get` result that hands its payload to a call reads
// the element and leaves it in its slot (AGORA-1395). The arm tells the
// runtime whether to empty the slot (`nurl_vec_slot_take_if`, condition
// false here); at -O0 the condition reached the runtime with garbage above
// its bit, read as true, and each element a lookup passed was emptied.
// bool_arg_abi.sh builds this at -O0 too.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Names {
    ( Vec String ) names
    i other
}

@ find Names p s name → i {
    : i n ( vec_len [String] . p names )
    : ~ i k 0
    : ~ i res -1
    ~ < k n {
        : ?String lo ( vec_get [String] . p names k )
        : s raw ?? lo { T x → ( string_data x ) F → `` }
        ? == 1 ( nurl_str_eq raw name ) { = res k = k n } {}
        = k + k 1
    }
    ^ res
}

@ total_len Names p → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k ( vec_len [String] . p names ) {
        : ?String lo ( vec_get [String] . p names k )
        = t + t ?? lo { T x → ( string_len x ) F → 0 }
        = k + k 1
    }
    ^ t
}

@ main → i {
    : Names p @ Names { ( vec_new [String] ) 0 }
    ( vec_push [String] . p names ( string_from `alpha` ) )
    ( vec_push [String] . p names ( string_from `beta` ) )
    ( vec_push [String] . p names ( string_from `gamma` ) )
    ( nurl_println_int ( find p `gamma` ) )
    ( nurl_println_int ( find p `alpha` ) )
    ( nurl_println_int ( find p `beta` ) )
    ( nurl_println_int ( total_len p ) )
    ( nurl_println_int ( total_len p ) )
    ^ 0
}
