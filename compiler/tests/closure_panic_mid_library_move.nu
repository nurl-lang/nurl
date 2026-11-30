// A caller's closure that panics under `recover` part-way through a library
// routine that moves the container's elements (AGORA-1063): sort_by's
// comparator, btree_remove's comparator, map_set / set_add's hash_fn during
// a rehash, map_clone_with's clone_k / clone_v. For every k, the closure
// panics at its k-th call; afterwards the container holds each element
// once, its count is right, it is still usable, and every `% Drop` value's
// destructor has run exactly once — none on a value never made.
// (tools/fuzz/holes/ has the larger sweeps, checked under ASan/LSan.)
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

: ~ i g_left 0
: ~ i g_made 0
: ~ i g_dropped 0
: ~ i g_zero 0
: ~ i g_done 0

: Res { String tag i id }

% Drop Res {
    @ drop Res r → v {
        = g_dropped + g_dropped 1
        ? == . r id 0 { = g_zero + g_zero 1 } {}
    }
}

@ res i id → Res {
    = g_made + g_made 1
    : String t ( string_from `a tag long enough for the heap: ` )
    ( string_push_int t id )
    ^ @ Res { t id }
}

@ key i x → String {
    : String s ( string_from `a key long enough for the heap ` )
    ? < x 100 { ( string_push_str s `0` ) } {}
    ? < x 10 { ( string_push_str s `0` ) } {}
    ( string_push_int s x )
    ^ s
}

@ tick → v {
    = g_left - g_left 1
    ? == g_left 0 { ( panic `the closure panics` ) } {}
}

@ report s what i calls i bad → v {
    : String o ( string_from what )
    ( string_push_str o `: swept ` )
    ( string_push_int o calls )
    ( string_push_str o ` calls, ` )
    ? == bad 0 { ( string_push_str o `every state whole` ) } { ( string_push_str o `BROKEN states: ` ) ( string_push_int o bad ) }
    ( string_push_str o `, made - dropped = ` )
    ( string_push_int o - g_made g_dropped )
    ( string_push_str o `, destructors on zeros = ` )
    ( string_push_int o g_zero )
    ( nurl_println ( string_data o ) )
}

// ── sort_by ──────────────────────────────────────────────────────────

@ sort_body ( Vec Res ) xs → v {
    ( sort_by [Res] xs \ Res x Res y → i { ( tick ) ^ ( cmp_int . x id . y id ) } )
}

// ids 1..n: the first `sorted` in order, the rest shuffled. Whether the
// panicking sort finished; `bad` counts a Vec that is not a permutation.
@ sort_round i n i sorted i k inout i bad → b {
    : ~ b done F
    : ( Vec Res ) xs ( vec_new [Res] )
    : ~ i q 0
    ~ < q sorted { ( vec_push [Res] xs ( res + q 1 ) ) = q + q 1 }
    : ~ i j 0
    ~ < j - n sorted { ( vec_push [Res] xs ( res + + sorted 1 % * j 7 - n sorted ) ) = j + j 1 }
    = g_left k
    : !v PanicInfo r ( recover \ → v { ( sort_body xs ) } )
    ?? r { T _ → { = done T } F _ → {} }
    = g_left -1
    ( sort_body xs )
    : ~ i i 0
    : ~ b ok == ( vec_len [Res] xs ) n
    ~ < i ( vec_len [Res] xs ) {
        ? != . ( vec_at [Res] xs i ) id + i 1 { = ok F } {}
        = i + i 1
    }
    ? ! ok { = bad + bad 1 } {}
    ^ done
}

@ sort_sweep s what i n i sorted → v {
    = g_made 0
    = g_dropped 0
    = g_zero 0
    : ~ i bad 0
    : ~ i k 1
    : ~ b done F
    ~ ! done { = done ( sort_round n sorted k bad ) = k + k 1 }
    ( report what - k 1 bad )
}

// ── btree_remove ─────────────────────────────────────────────────────

@ bt_take ( BTree String Res ) m i x → v {
    : String probe ( key x )
    : ?Res got ( btree_remove [String Res] m probe \ String a String b → i { ( tick ) ^ ( cmp_string a b ) } )
}

@ bt_round i x i k inout i bad → b {
    : ( BTree String Res ) m ( btree_new [String Res] )
    : ( @ i String String ) c \ String a String b → i { ^ ( cmp_string a b ) }
    : ~ i q 0
    ~ < q 40 {
        : ?Res _p ( btree_set [String Res] m ( key + 1 % * q 37 40 ) ( res + 1 % * q 37 40 ) c )
        = q + q 1
    }
    = g_left k
    : !v PanicInfo r ( recover \ → v { ( bt_take m x ) } )
    = g_left -1
    : ~ b done F
    ?? r { T _ → { = done T } F _ → {} }
    : i gone ? done x -1
    : ~ b ok == ( btree_len [String Res] m ) ? done 39 40
    : ~ i y 1
    ~ <= y 40 {
        : String q ( key y )
        : ?Res got ( btree_get [String Res] m q c )
        ?? got {
            T rv → { ? | == y gone != . rv id y { = ok F } {} }
            F _ → { ? != y gone { = ok F } {} }
        }
        = y + y 1
    }
    ? ! ok { = bad + bad 1 } {}
    ^ done
}

@ bt_sweep → v {
    = g_made 0
    = g_dropped 0
    = g_zero 0
    : ~ i bad 0
    : ~ i calls 0
    : ~ i x 1
    ~ <= x 40 {
        : ~ i k 1
        : ~ b done F
        ~ ! done { = done ( bt_round x k bad ) = k + k 1 = calls + calls 1 }
        = x + x 1
    }
    ( report `btree_remove, 40 keys, each removed` calls bad )
}

// ── map_set / set_add rehash ─────────────────────────────────────────

@ map_fill ( HashMap String Res ) m → v {
    : ~ i q 1
    ~ <= q 40 {
        : ?Res _p ( map_set [String Res] m ( key q ) ( res q ) \ String s → i { ( tick ) ^ ( hash_string ( string_data s ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
        = g_done + g_done 1
        = q + q 1
    }
}

@ map_round i k inout i bad → b {
    : ( HashMap String Res ) m ( map_new [String Res] )
    = g_left k
    = g_done 0
    : !v PanicInfo r ( recover \ → v { ( map_fill m ) } )
    = g_left -1
    : ~ b done F
    ?? r { T _ → { = done T } F _ → {} }
    : ( @ i String ) h \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) e \ String a String b → b { ^ ( string_eq a b ) }
    : ~ b ok == ( map_len [String Res] m ) g_done
    : ~ i x 1
    ~ <= x 40 {
        : String q ( key x )
        // (each key holds its own value: a rehash that swapped two would
        // keep the keys, the count and the destructor totals)
        : ?Res got ( map_get [String Res] m q h e )
        ?? got {
            T rv → { ? | > x g_done != . rv id x { = ok F } {} }
            F _ → { ? <= x g_done { = ok F } {} }
        }
        = x + x 1
    }
    : ?Res _p ( map_set [String Res] m ( key 1000 ) ( res 1000 ) h e )
    ? ! ok { = bad + bad 1 } {}
    ^ done
}

@ set_fill ( Set String ) st → v {
    : ~ i q 1
    ~ <= q 40 {
        : b _a ( set_add [String] st ( key q ) \ String s → i { ( tick ) ^ ( hash_string ( string_data s ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
        = g_done + g_done 1
        = q + q 1
    }
}

@ set_round i k inout i bad → b {
    : ( Set String ) st ( set_new [String] )
    = g_left k
    = g_done 0
    : !v PanicInfo r ( recover \ → v { ( set_fill st ) } )
    = g_left -1
    : ~ b done F
    ?? r { T _ → { = done T } F _ → {} }
    : ( @ i String ) h \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) e \ String a String b → b { ^ ( string_eq a b ) }
    : ~ b ok == ( set_len [String] st ) g_done
    : ~ i x 1
    ~ <= x 40 {
        : String q ( key x )
        ? != ( set_contains [String] st q h e ) <= x g_done { = ok F } {}
        = x + x 1
    }
    : b _a ( set_add [String] st ( key 1000 ) h e )
    ? ! ok { = bad + bad 1 } {}
    ^ done
}

// ── Set_clone, through a library handle's own `_clone` ───────────────

: Tok { i id }

@ Tok_drop sink Tok t → v {
    = g_dropped + g_dropped 1
    ? == . t id 0 { = g_zero + g_zero 1 } {}
}

@ Tok_clone Tok t → Tok {
    ( tick )
    = g_made + g_made 1
    ^ @ Tok { . t id }
}

@ tok i id → Tok {
    = g_made + g_made 1
    ^ @ Tok { id }
}

@ set_dup ( Set Tok ) st → v { : ( Set Tok ) c ( Set_clone [Tok] st ) }

@ set_clone_sweep → v {
    = g_made 0
    = g_dropped 0
    = g_zero 0
    : ( @ i Tok ) h \ Tok t → i { ^ ( hash_int . t id ) }
    : ( @ b Tok Tok ) e \ Tok a Tok b → b { ^ == . a id . b id }
    : ~ i bad 0
    : ~ i k 1
    {
        : ( Set Tok ) st ( set_new [Tok] )
        : ~ i q 1
        ~ <= q 10 { : b _a ( set_add [Tok] st ( tok q ) h e ) = q + q 1 }
        : ~ b done F
        ~ ! done {
            = g_left k
            : !v PanicInfo r ( recover \ → v { ( set_dup st ) } )
            = g_left -1
            ?? r { T _ → { = done T } F _ → {} }
            ? != ( set_len [Tok] st ) 10 { = bad + bad 1 } {}
            = k + k 1
        }
    }
    ( report `Set_clone, 10 handles` - k 1 bad )
}

// ── map_clone_with ───────────────────────────────────────────────────

@ dup ( HashMap String Res ) m → v {
    : ( HashMap String Res ) c ( map_clone_with [String Res] m \ String s → String { ( tick ) ^ ( string_clone s ) } \ Res r → Res { ( tick ) ^ ( res . r id ) } )
}

@ clone_sweep → v {
    = g_made 0
    = g_dropped 0
    = g_zero 0
    : ( @ i String ) h \ String s → i { ^ ( hash_string ( string_data s ) ) }
    : ( @ b String String ) e \ String a String b → b { ^ ( string_eq a b ) }
    : ~ i bad 0
    : ~ i k 1
    {
        : ( HashMap String Res ) m ( map_new [String Res] )
        : ~ i q 1
        ~ <= q 10 { : ?Res _p ( map_set [String Res] m ( key q ) ( res q ) h e ) = q + q 1 }
        : ~ b done F
        ~ ! done {
            = g_left k
            : !v PanicInfo r ( recover \ → v { ( dup m ) } )
            = g_left -1
            ?? r { T _ → { = done T } F _ → {} }
            ? != ( map_len [String Res] m ) 10 { = bad + bad 1 } {}
            = k + k 1
        }
    }
    ( report `map_clone_with, 10 entries` - k 1 bad )
}

@ main → i {
    ( sort_by_sweeps )
    ( bt_sweep )
    = g_made 0
    = g_dropped 0
    = g_zero 0
    : ~ i bad 0
    : ~ i k 1
    : ~ b done F
    ~ ! done { = done ( map_round k bad ) = k + k 1 }
    ( report `map_set, 40 inserts (8 -> 64 slots)` - k 1 bad )
    : ~ i bad2 0
    = k 1
    = done F
    ~ ! done { = done ( set_round k bad2 ) = k + k 1 }
    ( report `set_add, 40 adds (8 -> 64 slots)` - k 1 bad2 )
    ( clone_sweep )
    ( set_clone_sweep )
    ^ 0
}

@ sort_by_sweeps → v {
    ( sort_sweep `sort_by, 18 shuffled (insertion)` 18 0 )
    ( sort_sweep `sort_by, 60 shuffled (partition)` 60 0 )
    ( sort_sweep `sort_by, 60 sorted + 20 appended (tail merge)` 80 60 )
}
