// `( eat x \ ( may n ) )`, `eat` defined below: the `\` leaves the function before the call has read `x`.
// Closed: what was released there was a value nobody had read yet. AGORA-1923. ASan: bad free.
// map: §7.6 | A2 | runs-clean | - | a binding named as an argument owns its value until the call runs
$ `stdlib/core/vec.nu`

@ may i n → !i i { ? > n 2 { ^ @ !i i { F 7 } } {} ^ @ !i i { T n } }

@ go i n → !i i {
    : ( Vec i ) x ( vec_new [i] )
    ( vec_push [i] x n )
    : i r ( eat x \ ( may n ) )
    ^ @ !i i { T r }
}

@ main → i {
    ( nurl_println_int ?? ( go 1 ) { T v → v F e → - 0 e } )
    ( nurl_println_int ?? ( go 5 ) { T v → v F e → - 0 e } )
    ^ 0
}

@ eat ( Vec i ) v i k → i { : i n + k ( vec_len [i] v ) ( done v ) ^ n }

@ done sink ( Vec i ) v → v {}
