// `( eat ( kk 1 ) ( cnt 1 ) )`, `eat` taking its first argument over, and `cnt` panics under a `recover`.
// Closed: the first argument, made for a callee that never ran, was released by nobody. AGORA-1902. ASan: leak.
// map: §7.6 | A2 | runs-clean | - | an argument that a call takes over is released where a later one panics
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ cnt i n → i { ? > n 0 { ( panic `boom` ) } {} ^ 3 }

@ eat sink String s i k → i { ^ + ( string_len s ) k }

@ main → i {
    ?? ( recover \ → v { ( nurl_println_int ( eat ( st 1 ) ( cnt 0 ) ) ) } ) { T _ → {} F e → ( nurl_println `caught` ) }
    ?? ( recover \ → v { ( nurl_println_int ( eat ( st 1 ) ( cnt 1 ) ) ) } ) { T _ → {} F e → ( nurl_println `caught` ) }
    ^ 0
}
