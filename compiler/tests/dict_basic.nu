// std/dict.nu — values under text keys, in the order their keys were set:
// at every size across the sizes where the way a key is found changes,
// with equal keys, with keys that hold a zero byte, through every way a
// copy is made, and with values whose destructor panics.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/panic.nu`

@ check s label b ok → v {
    ( nurl_print label )
    ( nurl_print ? ok `: ok\n` `: FAILED\n` )
}

@ key i k → String { ^ ( string_from ( nurl_str_cat `key-` ( nurl_str_int k ) ) ) }

// Entry k of `d` is key k with value `k + add`, in order and by name, and
// no other key is there.
@ holds ( Dict i ) d i n i add → b {
    ? != ( dict_len [i] d ) n { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : String name ( key k )
        ? | ! ( string_eq ( dict_key_at [i] d k ) name ) != ( dict_val_at [i] d k ) + k add { ^ F } {}
        ? != ?? ( dict_get [i] d ( string_data name ) ) { T v → v F _ → -1 } + k add { ^ F } {}
        ? ! ( dict_has [i] d ( string_data name ) ) { ^ F } {}
        = k + k 1
    }
    : String past ( key n )
    ^ & ! ( dict_has [i] d ( string_data past ) ) ! ( dict_has [i] d `` )
}

@ grown i n → ( Dict i ) {
    : ( Dict i ) d ( dict_new [i] )
    : ~ i k 0
    ~ < k n {
        : String name ( key k )
        : b _new ( dict_set [i] d ( string_data name ) k )
        = k + k 1
    }
    ^ d
}

// Every size from none to past two rebuilds of the chains: grown one by
// one, looked up at each size, then every value replaced in place.
@ every_size → b {
    : ( Dict i ) d ( dict_new [i] )
    : ~ i n 0
    ~ < n 140 {
        ? ! ( holds d n 0 ) { ^ F } {}
        : String name ( key n )
        ? ! ( dict_set [i] d ( string_data name ) n ) { ^ F } {}
        = n + n 1
    }
    : ~ i k 0
    ~ < k n {
        : String name ( key k )
        ? ( dict_set [i] d ( string_data name ) + k 1000 ) { ^ F } {}
        = k + k 1
    }
    ^ ( holds d n 1000 )
}

// `n` entries, each key twice: the first one is found and replaced.
@ equal_keys i n → b {
    : ( Vec ( DictEntry i ) ) v ( vec_new [( DictEntry i )] )
    : ~ i k 0
    ~ < k n {
        ( vec_push [( DictEntry i )] v ( dict_entry [i] ( key / k 2 ) k ) )
        = k + k 1
    }
    : ( Dict i ) d ( dict_from_entries [i] v )
    ? != ( dict_len [i] d ) n { ^ F } {}
    = k 0
    ~ < k / n 2 {
        : String name ( key k )
        ? != ?? ( dict_get [i] d ( string_data name ) ) { T x → x F _ → -1 } * 2 k { ^ F } {}
        ? ( dict_set [i] d ( string_data name ) -2 ) { ^ F } {}
        ? | != ( dict_val_at [i] d * 2 k ) -2 != ( dict_val_at [i] d + 1 * 2 k ) + 1 * 2 k { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A key is all of its bytes: a, zero, b is not the key a, for a lookup, for a
// set and beside it, and is found by its bytes.
@ zero_byte i n → b {
    : ( Vec ( DictEntry i ) ) v ( vec_new [( DictEntry i )] )
    : String odd ( string_from `a` )
    ( string_push_char odd 0 )
    ( string_push_char odd 98 )
    ( vec_push [( DictEntry i )] v ( dict_entry [i] odd 7 ) )
    ~ < ( vec_len [( DictEntry i )] v ) n { ( vec_push [( DictEntry i )] v ( dict_entry [i] ( key ( vec_len [( DictEntry i )] v ) ) 1 ) ) }
    : ( Dict i ) d ( dict_from_entries [i] v )
    ? ( dict_has [i] d `a` ) { ^ F } {}
    ? != ( string_len ( dict_key_at [i] d 0 ) ) 3 { ^ F } {}
    ? ! ( dict_set [i] d `a` 8 ) { ^ F } {}
    : String same ( string_clone ( dict_key_at [i] d 0 ) )
    ? ( dict_add [i] d same 9 ) { ^ F } {}
    ?? ( dict_get_bytes [i] d ( string_bytes same ) ) { T v → { ? != v 7 { ^ F } {} } F → { ^ F } }
    ?? ( dict_get [i] d `a` ) { T v → { ? != v 8 { ^ F } {} } F → { ^ F } }
    ^ & == ( dict_val_at [i] d 0 ) 7 == ( dict_len [i] d ) + n 1
}

: Holder { i tag ( Dict i ) names }

@ hold ( Dict i ) d → Holder { ^ @ Holder { 1 d } }

// A copy finds its own members, and changing it leaves the first as it was.
@ copies i n → b {
    : ( Dict i ) d ( grown n )
    : ( Dict i ) a ( dict_clone [i] d )
    : ( Dict i ) c ( mem_dup d )
    : Holder h ( hold d )
    : ( Vec ( Dict i ) ) one ( vec_new [( Dict i )] )
    ( vec_push [( Dict i )] one ( dict_clone [i] d ) )
    : ( Vec ( Dict i ) ) two ( vec_clone [( Dict i )] one )
    : ~ b ok & & ( holds a n 0 ) ( holds c n 0 ) ( holds . h names n 0 )
    ?? ( vec_get [( Dict i )] two 0 ) { T x → { = ok & ok ( holds x n 0 ) } F _ → { = ok F } }
    : String past ( key n )
    : b _new ( dict_set [i] a ( string_data past ) n )
    ^ & & ok ( holds a + n 1 0 ) ( holds d n 0 )
}

: Loud { i no String name }

% Drop Loud {
    @ drop sink Loud l → v { ? > . l no 0 { ( nurl_print `dropped ` ) ( nurl_println ( string_data . l name ) ) } {} ? == . l no 13 { ( nurl_panic `unlucky` ) } {} }
}

// A replaced value is dropped once, the new one is in its place, also when
// the old one's destructor panics; then all go with the Dict.
@ replaced → v {
    : ( Dict Loud ) d ( dict_new [Loud] )
    : b _a ( dict_set [Loud] d `x` @ Loud { 1 ( string_from `one` ) } )
    : b _b ( dict_set [Loud] d `y` @ Loud { 13 ( string_from `thirteen` ) } )
    : b _c ( dict_set [Loud] d `x` @ Loud { 2 ( string_from `two` ) } )
    ?? ( recover \ → v { : b _d ( dict_set [Loud] d `y` @ Loud { 3 ( string_from `three` ) } ) } ) {
        T _ → ( nurl_println `no panic` )
        F why → { ( nurl_print `panicked: ` ) ( nurl_println ( string_data . why msg ) ) }
    }
    ( nurl_println ( nurl_str_int ( dict_len [Loud] d ) ) )
}

@ main → i {
    ( check `every size from none to 140` ( every_size ) )
    ( check `equal keys, scanned` ( equal_keys 14 ) )
    ( check `equal keys, in chains` ( equal_keys 90 ) )
    ( check `a zero byte in a key, scanned` ( zero_byte 5 ) )
    ( check `a zero byte in a key, in chains` ( zero_byte 40 ) )
    ( check `copies of a small one` ( copies 9 ) )
    ( check `copies of a large one` ( copies 200 ) )
    ( check `twenty thousand keys` ( holds ( grown 20000 ) 20000 0 ) )
    ( replaced )
    ^ 0
}
