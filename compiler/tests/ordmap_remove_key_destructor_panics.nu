// ordmap_remove of an entry whose key's destructor (a library handle's own
// `_drop`) panics, under `recover`:
// both the key and the value leave the map before the key is dropped, so
// after the recover the map's keys and values still pair up (AGORA-1083;
// the key was dropped first, and the map was left with one key fewer than
// values: every later key read the value of its neighbour).
$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/ordmap.nu`
$ `stdlib/std/cmp.nu`

: Key { i id i boom }

// A package's handle: its drop and its copy are its own code.
@ Key_drop sink Key k → v { ? == . k boom 1 { ( panic `key destructor panics` ) } {} }

@ Key_clone Key k → Key { ^ @ Key { . k id 0 } }

@ kcmp Key a Key b → i { ^ ( cmp_int . a id . b id ) }

@ take ( OrdMap Key i ) m i id → v {
    : ?i got ( ordmap_remove [Key i] m @ Key { id 0 } \ Key a Key b → i { ^ ( kcmp a b ) } )
}

@ main → i {
    : ( OrdMap Key i ) m ( ordmap_new [Key i] )
    : ~ i q 0
    ~ < q 6 {
        : ?i _p ( ordmap_set [Key i] m @ Key { q ? == q 2 1 0 } * q 10 \ Key a Key b → i { ^ ( kcmp a b ) } )
        = q + q 1
    }
    : !v PanicInfo r ( recover \ → v { ( take m 2 ) } )
    ?? r { T _ → { ( nurl_println `no panic` ) } F e → { ( nurl_println ( string_data . e msg ) ) } }
    ( nurl_println ( nurl_str_cat `len ` ( nurl_str_int ( ordmap_len [Key i] m ) ) ) )
    : ~ i k 0
    ~ < k 6 {
        : ?i v ( ordmap_get [Key i] m @ Key { k 0 } \ Key a Key b → i { ^ ( kcmp a b ) } )
        ?? v {
            T x → { ( nurl_println ( nurl_str_cat ( nurl_str_cat `key ` ( nurl_str_int k ) ) ( nurl_str_cat ` -> ` ( nurl_str_int x ) ) ) ) }
            F _ → { ( nurl_println ( nurl_str_cat ( nurl_str_cat `key ` ( nurl_str_int k ) ) ` absent` ) ) }
        }
        = k + k 1
    }
    ^ 0
}
