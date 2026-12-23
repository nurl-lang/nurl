// swim_hostile.nu — what a SWIM node does with datagrams nobody honest
// sends (stdlib/std/swim.nu).
//
//   * a datagram cut anywhere is refused, and so is one that promises more
//     members than its bytes can hold;
//   * the member table stops growing: a new member takes a dead one's place,
//     and is not taken where everyone lives;
//   * gossip gets round to every member, not only to the first few.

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
    ^ 0
}
