// std/dict.nu with values that are handles: a cycle of counted references
// through a Dict is collected (docs/MEMORY.md §7.7), and a Dict that holds a
// handle whose copies are one state crosses to another thread only with
// every owner of that state (§6.5).
//
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/dist/crdt.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/thread.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

unsafe @ live → i { ^ - ( nurl_alloc_count ) ( nurl_free_count ) }

: Node { i id ( Dict ( Rc Node ) ) links }

@ node i k → ( Rc Node ) { ^ ( rc_new [Node] @ Node { k ( dict_new [( Rc Node )] ) } ) }

@ link ( Rc Node ) from s name ( Rc Node ) to → v {
    : Node n ( rc_get [Node] from )
    : b _new ( dict_set [( Rc Node )] . n links name ( rc_clone [Node] to ) )
}

@ ring i n → v {
    : ( Rc Node ) first ( node 0 )
    : ~ ( Rc Node ) last ( rc_clone [Node] first )
    : ~ i k 1
    ~ < k n {
        : ( Rc Node ) next ( node k )
        ( link last `next` next )
        ( link next `back` last )
        = last next
        = k + k 1
    }
    ( link last `next` first )
}

: Job { ( @ v ) run }

@ crossed s what ! v PanicInfo r → v {
    ( nurl_print what )
    ?? r {
        T _ → ( nurl_println `: crossed` )
        F e → { ( nurl_print `: ` ) ( nurl_println ( string_data . e msg ) ) }
    }
}

@ spawn_join ( @ v ) body → v {
    ?? ( thread_spawn body ) { T t → { ( thread_join t ) } F _ → ( nurl_panic `no thread` ) }
}

@ counters → ( Dict PNCounter ) {
    : ( Dict PNCounter ) d ( dict_new [PNCounter] )
    : b _new ( dict_set [PNCounter] d `hits` ( pncounter_new ) )
    ^ d
}

@ hit ( Dict PNCounter ) d → v {
    ?? ( dict_get [PNCounter] d `hits` ) { T c → ( pncounter_inc c 1 1 ) F _ → {} }
}

@ all_go → v {
    : ( Dict PNCounter ) d ( counters )
    ( spawn_join \ → v { ( hit d ) } )
}

@ one_stays → v {
    : ( Dict PNCounter ) d ( counters )
    : PNCounter kept ( pncounter_new )
    : b _new ( dict_set [PNCounter] d `kept` ( PNCounter_share kept ) )
    : Job j @ Job { \ → v { ( hit d ) } }
    ( spawn_join . j run )
    ( pncounter_inc kept 2 1 )
}

@ main → i {
    : i before ( live )
    ( ring 2 )
    ( ring 40 )
    ( rc_collect )
    ( nurl_print `blocks left by the rings: ` )
    ( nurl_println ( nurl_str_int - ( live ) before ) )
    ( crossed `every owner goes` ( recover \ → v { ( all_go ) } ) )
    ( crossed `one owner stays` ( recover \ → v { ( one_stays ) } ) )
    ^ 0
}
