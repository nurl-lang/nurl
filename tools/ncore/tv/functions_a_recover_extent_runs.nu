$ `stdlib/std/panic.nu`
$ `stdlib/core/string.nu`

: Bomb { String tag i boom }

% Drop Bomb { @ drop Bomb b → v { ( nurl_print `` ) } }

: Two { Bomb first Bomb mid Bomb last }

@ bomb i k → Bomb { ^ @ Bomb { ( string_from `a tag long enough for the heap` ) k } }

@ late i on → Bomb { ? == on 1 { ( panic `panic while building` ) } {} ^ ( bomb 9 ) }

@ eat sink Bomb x i on → i { ? == on 1 { ( panic `panic in the sink` ) } {} ^ . x boom }

@ flat → v { : Bomb b ( bomb 0 ) : Two t @ Two { b ( bomb 1 ) ( late 1 ) } }

@ handed i on → i { : Bomb w ( bomb 2 ) ? == on 2 { : i m ( eat w 0 ) } {} : Bomb c ( late on ) ^ 0 }

@ outside i on → v { : Bomb b ( bomb 0 ) ? == on 2 { : i n ( eat b 0 ) } {} : Bomb c ( late on ) }

@ run ( @ v i ) f i on → v { ( f on ) }

: Holder { i k }

@ indrop i on → v { : Bomb b ( bomb 0 ) ? == on 2 { : i n ( eat b 0 ) } {} : Bomb c ( late on ) }

% Drop Holder { @ drop Holder h → v { ( indrop . h k ) } }

@ hold i k → v { : Holder h @ Holder { k } }

@ main → i {
    : ( @ v ) body \ → v { ( flat ) : i n ( handed 1 ) ( run \ i x → v { ( outside x ) } 1 ) ( hold 1 ) }
    : !v PanicInfo a ( recover body )
    ( outside 0 )
    ^ 0
}
