// relay_server_live.nu — stdlib/net/relay.nu with real connections.
//
//   * a frame reaches the peer it names, a group's frame every member but
//     its sender;
//   * two connections under one key: the first registered gets the frames,
//     and the second takes over when the first is gone;
//   * a connection that ends leaves nothing behind: the server knew every
//     client and every group for as long as it ran;
//   * the limits: connections under one key, groups per connection;
//   * a peer that does not read does not fill the server's memory.
//
// requires: live fibers

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/net/relay.nu`

@ key i seed → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k 32 { ( vec_push [u] v # u + seed k ) = k + k 1 }
    ^ v
}

@ say s label b ok → v { ( nurl_print label ) ( nurl_println ? ok `: yes` `: NO` ) }

@ number s label i n → v { ( nurl_print label ) ( nurl_print `: ` ) ( nurl_println_int n ) }

@ join_as i port ( Vec u ) pk → RelayClient {
    ?? ( relay_dial `127.0.0.1` port ) {
        T rc → {
            ( relay_set_timeout rc 3000 )
            ?? ( relay_register rc pk ) { T _ → {} F _ → ( nurl_println `register failed` ) }
            ^ rc
        }
        F _ → { ( nurl_println `dial failed` ) ^ @ RelayClient { ( tcp_conn_none ) } }
    }
}

@ sent ! v NetErr r → v { ?? r { T _ → {} F _ → ( nurl_println `send failed` ) } }

@ text ( Vec u ) b → String {
    : String s ( string_new )
    ( string_push_window s ( slice_from_vec [u] b ) 0 ( vec_len [u] b ) )
    ^ s
}

// The next message's payload, or what happened instead.
@ next RelayClient rc → String {
    ?? ( relay_recv rc ) {
        T m → { ^ ( text . m payload ) }
        F → { ^ ( string_from `nothing` ) }
    }
}

@ show s label String got → v { ( nurl_print label ) ( nurl_print `: ` ) ( nurl_println ( string_data got ) ) }

// Until the server has seen `n` clients (what it knows is a moment behind
// what a client did).
@ until_clients RelayServer rs i n → b {
    : ~ i k 0
    ~ < k 200 {
        ? == n ( relay_server_clients rs ) { ^ T } {}
        ( sleep_ms 10 )
        = k + k 1
    }
    ^ F
}

@ until_groups RelayServer rs i n → b {
    : ~ i k 0
    ~ < k 200 {
        ? == n ( relay_server_groups rs ) { ^ T } {}
        ( sleep_ms 10 )
        = k + k 1
    }
    ^ F
}

@ clients RelayServer rs → v {
    : i port ( relay_server_port rs )
    : ( Vec u ) ka ( key 1 )
    : ( Vec u ) kb ( key 50 )
    : ( Vec u ) kc ( key 100 )
    : ( Vec u ) g ( bytes_from_str `the group` )
    : RelayClient a ( join_as port ka )
    : RelayClient b ( join_as port kb )
    : RelayClient c ( join_as port kc )
    ( say `three registered` ( until_clients rs 3 ) )

    ( sent ( relay_send a kb ( bytes_from_str `a to b` ) ) )
    ( show `b hears` ( next b ) )
    ( sent ( relay_send b ka ( bytes_from_str `b to a` ) ) )
    ( show `a hears` ( next a ) )

    // A frame to b after the join on the same connection: the join is done.
    ( sent ( relay_group_join b g ) )
    ( sent ( relay_send b kb ( bytes_from_str `b joined` ) ) )
    ( show `b hears` ( next b ) )
    ( sent ( relay_group_join c g ) )
    ( sent ( relay_group_join c g ) )
    ( sent ( relay_send c kc ( bytes_from_str `c joined` ) ) )
    ( show `c hears` ( next c ) )
    ( sent ( relay_group_join a g ) )
    ( sent ( relay_broadcast a g ( bytes_from_str `to all` ) ) )
    ( sent ( relay_send a ka ( bytes_from_str `a's own` ) ) )
    ( show `b hears` ( next b ) )
    ( show `c hears` ( next c ) )
    ( show `a hears` ( next a ) )
    ( number `groups` ( relay_server_groups rs ) )
    ( sent ( relay_group_leave c g ) )
    ( sent ( relay_send c kc ( bytes_from_str `c left` ) ) )
    ( show `c hears` ( next c ) )
    ( sent ( relay_broadcast a g ( bytes_from_str `to the rest` ) ) )
    ( sent ( relay_send a kc ( bytes_from_str `only c` ) ) )
    ( show `b hears` ( next b ) )
    ( show `c hears` ( next c ) )

    // b's key twice.
    : RelayClient b2 ( join_as port kb )
    ( say `b2 registered` ( until_clients rs 4 ) )
    ( sent ( relay_send a kb ( bytes_from_str `to the first b` ) ) )
    ( show `b hears` ( next b ) )
    ( relay_close b )
    ( say `b gone` ( until_clients rs 3 ) )
    ( sent ( relay_send a kb ( bytes_from_str `to the other b` ) ) )
    ( show `b2 hears` ( next b2 ) )

    // Another key on the same connection.
    ( sent ( relay_register b2 ( key 150 ) ) )
    ( sent ( relay_send b2 ( key 150 ) ( bytes_from_str `renamed` ) ) )
    ( show `b2 hears` ( next b2 ) )
    ( number `clients` ( relay_server_clients rs ) )
    ( relay_close b2 )
    ( relay_close c )
    ( relay_close a )
    ( say `nobody left` ( until_clients rs 0 ) )
    ( say `no group left` ( until_groups rs 0 ) )
}

@ limits RelayServer rs → v {
    : i port ( relay_server_port rs )
    // One more than the key has room for.
    : ( Vec u ) k ( key 7 )
    : ( Vec RelayClient ) same ( vec_new [RelayClient] )
    : ~ i i 0
    ~ < i RELAY_MAX_PER_KEY { ( vec_push [RelayClient] same ( join_as port k ) ) = i + i 1 }
    ( say `a key is full` ( until_clients rs RELAY_MAX_PER_KEY ) )
    : RelayClient extra ( join_as port k )
    ( show `one more hears` ( next extra ) )
    ( number `still` ( relay_server_clients rs ) )
    ~ c same { ( relay_close c ) }
    ( say `all gone` ( until_clients rs 0 ) )

    // A key of another length, and too many groups.
    ( show `a short key hears` ( next ( join_as port ( bytes_from_str `short` ) ) ) )
    : RelayClient many ( join_as port k )
    = i 0
    ~ < i RELAY_MAX_GROUPS {
        : String name ( string_from `g` )
        ( string_push_int name i )
        ( sent ( relay_group_join many ( bytes_from_str ( string_data name ) ) ) )
        = i + i 1
    }
    ( sent ( relay_send many k ( bytes_from_str `in every group` ) ) )
    ( show `many hears` ( next many ) )
    ( number `groups` ( relay_server_groups rs ) )
    ( sent ( relay_group_join many ( bytes_from_str `one more` ) ) )
    ( show `many hears` ( next many ) )
    ( say `gone with its groups` & ( until_clients rs 0 ) ( until_groups rs 0 ) )
}

// Six clients in two groups each; one after another leaves the first, not in
// the order they came. Who is still in it hears the next frame, and who has
// left does not.
@ leavers RelayServer rs → v {
    : i port ( relay_server_port rs )
    : ( Vec u ) g ( bytes_from_str `first` )
    : ( Vec u ) h ( bytes_from_str `second` )
    : ( Vec RelayClient ) all ( vec_new [RelayClient] )
    : ~ i i 0
    ~ < i 6 {
        : RelayClient c ( join_as port ( key + 1 * 30 i ) )
        ? == 0 & i 1 { ( sent ( relay_group_join c h ) ) } {}
        ( sent ( relay_group_join c g ) )
        ? != 0 & i 1 { ( sent ( relay_group_join c h ) ) } {}
        // (a frame to itself after the joins: they are done)
        ( sent ( relay_send c ( key + 1 * 30 i ) ( bytes_from_str `in` ) ) )
        ( show `joined` ( next c ) )
        ( vec_push [RelayClient] all c )
        = i + i 1
    }
    : ( Vec i ) order ( vec_new [i] )
    ( vec_push [i] order 2 ) ( vec_push [i] order 0 ) ( vec_push [i] order 5 ) ( vec_push [i] order 3 )
    ~ who order {
        : RelayClient c ( vec_at [RelayClient] all who )
        ( sent ( relay_group_leave c g ) )
        // The one that left sends to both groups, then to everybody alone.
        ( sent ( relay_broadcast c g ( bytes_from_str `g` ) ) )
        ( sent ( relay_broadcast c h ( bytes_from_str `h` ) ) )
        ( number `left` who )
        = i 0
        ~ < i 6 {
            ( sent ( relay_send c ( key + 1 * 30 i ) ( bytes_from_str `.` ) ) )
            : String heard ( string_new )
            : ~ b more T
            ~ more { : String one ( next ( vec_at [RelayClient] all i ) ) ( string_append heard one ) = more ! ( string_eq one ( string_from `.` ) ) }
            ( nurl_print `  ` )
            ( nurl_print ( string_data heard ) )
            = i + i 1
        }
        ( nurl_print `\n` )
    }
    ~ c all { ( relay_close c ) }
    ( say `all gone, groups too` & ( until_clients rs 0 ) ( until_groups rs 0 ) )
}

// 40 frames of 4 MiB to a peer that reads none: more than its queue takes.
// What it reads afterwards is whole frames, and fewer.
@ flood RelayServer rs → v {
    : i port ( relay_server_port rs )
    : ( Vec u ) ka ( key 1 )
    : ( Vec u ) kb ( key 50 )
    : RelayClient a ( join_as port ka )
    : RelayClient b ( join_as port kb )
    ( until_clients rs 2 )
    : ( Vec u ) big ( vec_zeroed [u] 4194304 )
    : ~ i i 0
    ~ < i 40 { ( sent ( relay_send a kb big ) ) = i + i 1 }
    ( sent ( relay_send a ka ( bytes_from_str `all sent` ) ) )
    ( show `a hears` ( next a ) )
    ( relay_set_timeout b 1000 )
    : ~ i whole 0
    : ~ b more T
    ~ more {
        ?? ( relay_recv b ) {
            T m → { ? == ( vec_len [u] . m payload ) 4194304 { = whole + whole 1 } { ( nurl_println `a frame of another size` ) } }
            F → { = more F }
        }
    }
    ( say `b got some` >= whole 15 )
    ( say `and not all` < whole 40 )
    ( relay_close a )
    ( relay_close b )
    ( say `both gone` ( until_clients rs 0 ) )
}

@ main → i {
    ?? ( relay_server_start `127.0.0.1` 0 ) {
        T rs → {
            : RelayServer served ( RelayServer_share rs )
            ?? ( thread_spawn \ → v { ( relay_server_run served ) } ) {
                T th → {
                    ( clients rs )
                    ( limits rs )
                    ( leavers rs )
                    ( flood rs )
                    ( relay_server_stop rs )
                    ( thread_join th )
                    ( nurl_println `stopped` )
                }
                F _ → { ( nurl_println `no thread` ) ^ 1 }
            }
        }
        F _ → { ( nurl_println `cannot listen` ) ^ 1 }
    }
    ^ 0
}
