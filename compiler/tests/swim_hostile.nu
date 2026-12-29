// swim_hostile.nu — what a SWIM node does with datagrams nobody honest
// sends (stdlib/std/swim.nu).
//
//   * a datagram cut anywhere is refused, and so is one that promises more
//     members than its bytes can hold;
//   * the member table stops growing: a new member takes a dead one's place,
//     and is not taken where everyone lives;
//   * gossip gets round to every member, not only to the first few;
//   * a node full of the longest hosts still sends what a node can read;
//   * a flood of ACKs nobody waits for leaves the one that counts its room.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/swim.nu`

@ show s label i v → v { ( nurl_print label ) ( nurl_println_int v ) }

@ host_of i k → String {
    : String h ( string_from `h` )
    ( string_push_int h k )
    ^ h
}

@ put MemberTable t i k MemberState st → b {
    : String h ( host_of k )
    ^ ( mtable_apply t ( member_new ( string_data h ) 9000 0 st ) )
}

@ ack i seq → SwimMsg {
    ^ @ SwimMsg { @ SwimMsgType { MtAck } seq ( string_from `127.0.0.1` ) 1 ( string_new ) 0 ( vec_new [Member] ) }
}

@ long_host i len i k → String {
    : String h ( host_of k )
    ~ < ( string_len h ) len { ( string_push_str h `x` ) }
    ^ h
}

unsafe @ node → v {
    ?? ( swim_node_new `127.0.0.1` 0 1000 100 1000 ) {
        T nd → {
            : *SwimNodeImpl n ( _SwimNode_ptr nd )
            : MemberTable t ( swim_table nd )
            : ~ i k 0
            ~ < k 50 {
                : String h ( long_host SWIM_MAX_HOST k )
                ( mtable_apply t ( member_new ( string_data h ) 9000 0 @ MemberState { MAlive } ) )
                = k + k 1
            }
            : ~ i worst 0
            : ~ i least 100
            : String target ( long_host SWIM_MAX_HOST 1 )
            = k 0
            ~ < k 200 {
                : SwimMsg m ( _swim_msg_make n @ SwimMsgType { MtPingReq } 7 ( string_data target ) 9000 )
                : ( Vec u ) wire ( swim_msg_encode m )
                ? > ( vec_len [u] wire ) worst { = worst ( vec_len [u] wire ) } {}
                ?? ( swim_msg_decode wire ) {
                    T back → { ? < ( vec_len [Member] . back gossip ) least { = least ( vec_len [Member] . back gossip ) } {} }
                    F _ → { = least -1 }
                }
                = k + k 1
            }
            ( nurl_println ? <= worst SWIM_MAX_DATAGRAM `every message fits` `too long to read` )
            ( show `members told, at least: ` least )

            : i seq ( _swim_await_seq n )
            = k 0
            ~ < k 5000 { ( _swim_handle n ( ack 0 ) ) = k + k 1 }
            ( show `ACKs kept that nobody waits for: ` ( vec_len [i] . n acked ) )
            ( _swim_handle n ( ack seq ) )
            ( _swim_handle n ( ack seq ) )
            ( nurl_println ? ( _swim_got_ack n seq ) `the one that counts came` `the one that counts was lost` )
            ( show `kept: ` ( vec_len [i] . n acked ) )
        }
        F _ → { ( nurl_println `no socket` ) }
    }
}

@ main → i {
    : ( Vec Member ) g ( vec_new [Member] )
    ( vec_push [Member] g ( member_new `10.0.0.5` 50001 3 @ MemberState { MAlive } ) )
    ( vec_push [Member] g ( member_new `10.0.0.6` 50002 4 @ MemberState { MSuspect } ) )
    : ( Vec u ) wire ( swim_msg_encode @ SwimMsg { @ SwimMsgType { MtPing } 7
        ( string_from `a` ) 1 ( string_from `b` ) 2 g } )

    // Every prefix but the whole one.
    : ~ i refused 0
    : ~ i cut 0
    ~ < cut ( vec_len [u] wire ) {
        : ( Vec u ) part ( vec_new [u] )
        : ~ i j 0
        ~ < j cut { ( vec_push [u] part ( vec_at [u] wire j ) ) = j + j 1 }
        ?? ( swim_msg_decode part ) {
            T m → { ( show `decoded a datagram cut at ` cut ) }
            F e → { ?? # SwimErr e { SwShort → { = refused + refused 1 } _ → {} } }
        }
        = cut + cut 1
    }
    ( show `cut and refused, all but: ` - ( vec_len [u] wire ) refused )

    // 65 535 members promised, none sent. The count is the last two bytes of
    // an empty message.
    : ( Vec u ) liar ( swim_msg_encode @ SwimMsg { @ SwimMsgType { MtPing } 7
        ( string_from `a` ) 1 ( string_from `b` ) 2 ( vec_new [Member] ) } )
    : i n ( vec_len [u] liar )
    ( vec_set [u] liar - n 2 # u 255 )
    ( vec_set [u] liar - n 1 # u 255 )
    ?? ( swim_msg_decode liar ) {
        T m → { ( nurl_print `the liar was believed\n` ) }
        F e → { ( nurl_print `the liar: ` ) ( nurl_print ( swim_err_name # SwimErr e ) ) ( nurl_print `\n` ) }
    }

    // A host longer than a host may be.
    : ( Vec Member ) lg ( vec_new [Member] )
    : String lh ( long_host + SWIM_MAX_HOST 1 1 )
    ( vec_push [Member] lg ( member_new ( string_data lh ) 1 0 @ MemberState { MAlive } ) )
    ?? ( swim_msg_decode ( swim_msg_encode @ SwimMsg { @ SwimMsgType { MtPing } 7 ( string_from `a` ) 1 ( string_from `b` ) 2 lg } ) ) {
        T m → { ( nurl_println `the long host was believed` ) }
        F e → { ( nurl_println `the long host is refused` ) }
    }

    // A table full of the living takes nobody.
    : MemberTable t ( mtable_new `self` 7000 0 )
    : ~ i taken 0
    : ~ i k 0
    ~ < k + SWIM_MAX_MEMBERS 500 {
        ? ( put t k @ MemberState { MAlive } ) { = taken + taken 1 } {}
        = k + k 1
    }
    ( show `taken over the limit: ` - taken SWIM_MAX_MEMBERS )
    ( show `size over the limit: ` - ( mtable_count t ) SWIM_MAX_MEMBERS )

    // One that dies and comes back leaves no place, however often.
    = k 0
    : String h9 ( host_of 9 )
    ~ < k 3000 {
        ( mtable_apply t ( member_new ( string_data h9 ) 9000 + 1 * k 2 @ MemberState { MDead } ) )
        ( mtable_apply t ( member_new ( string_data h9 ) 9000 + 2 * k 2 @ MemberState { MAlive } ) )
        = k + k 1
    }
    ( nurl_println ? ( put t 99999 @ MemberState { MAlive } ) `took the place of the living` `nobody died` )

    // Three die: exactly three places.
    : String h5 ( host_of 5 )
    : String h77 ( host_of 77 )
    : String h8000 ( host_of 8000 )
    ( put t 5 @ MemberState { MDead } )
    ( put t 77 @ MemberState { MDead } )
    ( put t 8000 @ MemberState { MDead } )
    = taken 0
    = k 100000
    ~ < k 100010 {
        ? ( put t k @ MemberState { MAlive } ) { = taken + taken 1 } {}
        = k + k 1
    }
    ( show `places of the dead: ` taken )
    ( show `the dead are gone: ` + ( mtable_state_of t ( string_data h5 ) 9000 )
    + ( mtable_state_of t ( string_data h77 ) 9000 ) ( mtable_state_of t ( string_data h8000 ) 9000 ) )
    : String nh ( host_of 100001 )
    ( show `the new one is: ` ( mtable_state_of t ( string_data nh ) 9000 ) )

    // Gossip of 6 at a time over 40 members: everyone is heard of.
    : MemberTable small ( mtable_new `self` 7000 0 )
    = k 0
    ~ < k 40 { ( put small k @ MemberState { MAlive } ) = k + k 1 }
    : MemberTable heard ( mtable_new `other` 7001 0 )
    : ~ i round 0
    ~ < round 400 {
        : ( Vec Member ) told ( mtable_gossip small 6 )
        ~ m told { ( mtable_apply heard m ) }
        = round + round 1
    }
    ( show `heard of: ` ( mtable_count heard ) )
    ( node )
    ^ 0
}
