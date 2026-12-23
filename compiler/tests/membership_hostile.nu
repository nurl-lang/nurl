// membership_hostile.nu — what the overlay's member table does with gossip
// nobody honest sends (stdlib/net/membership.nu).
//
//   * a message cut anywhere is none, and so is one that promises more
//     members than its bytes can hold;
//   * the table stops growing: a new member takes a dead one's place, and is
//     not taken where everyone lives; a name longer than a key is no member;
//   * gossip goes round every member, not only the first few.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/net/membership.nu`

@ show s label i v → v { ( nurl_print label ) ( nurl_println_int v ) }

@ key i k → ( Vec u ) {
    : ( Vec u ) v ( vec_zeroed [u] 24 )
    ( bytes_push_u64_be v # u64 k )
    ^ v
}

@ put PkMemberTable t i k i st i inc → b { ^ ( pktable_apply t ( key k ) st inc 0 ) }

@ main → i {
    : ( Vec u ) me ( key 1000000 )
    : PkMemberTable two ( pktable_new me 1000 5000 3 8 )
    ( put two 1 0 7 )
    ( put two 2 1 9 )
    : ( Vec u ) wire ( pkmsg_encode @ PkMsg { ( pk_pingreq ) 5 ( key 3 ) ( pktable_gossip two 8 ) } )
    : ~ i refused 0
    : ~ i cut 0
    ~ < cut ( vec_len [u] wire ) {
        ?? ( pkmsg_decode ( bytes_slice wire 0 cut ) ) {
            T _ → ( show `decoded a message cut at ` cut )
            F → { = refused + refused 1 }
        }
        = cut + cut 1
    }
    ( show `cut and refused, all but: ` - ( vec_len [u] wire ) refused )
    ( show `the whole one has: ` ?? ( pkmsg_decode wire ) { T m → ( vec_len [PkMember] . m gossip ) F → -1 } )

    // 65 535 members promised, none sent: the count is the last two bytes.
    : ( Vec u ) liar ( pkmsg_encode @ PkMsg { ( pk_ping ) 5 ( vec_new [u] ) ( vec_new [PkMember] ) } )
    : i n ( vec_len [u] liar )
    ( vec_set [u] liar - n 2 # u 255 )
    ( vec_set [u] liar - n 1 # u 255 )
    ( nurl_println ?? ( pkmsg_decode liar ) { T _ → `the liar was believed` F → `the liar: none` } )

    // Full of the living.
    : PkMemberTable t ( pktable_new me 1000 5000 3 8 )
    : ~ i taken 0
    : ~ i k 0
    ~ < k + PK_MAX_MEMBERS 500 {
        ? ( put t k 0 1 ) { = taken + taken 1 } {}
        = k + k 1
    }
    ( show `taken over the limit: ` - taken PK_MAX_MEMBERS )
    ( show `size over the limit: ` - ( pktable_count t ) PK_MAX_MEMBERS )
    ( show `the last one taken is: ` ( pktable_state_of t ( key - PK_MAX_MEMBERS 1 ) ) )

    // Four die, one of them comes back: three places.
    ( put t 5 2 1 )
    ( put t 77 2 1 )
    ( put t 4000 2 1 )
    ( put t 8000 2 1 )
    ( put t 4000 0 2 )
    = taken 0
    = k 100000
    ~ < k 100010 {
        ? ( put t k 0 1 ) { = taken + taken 1 } {}
        = k + k 1
    }
    ( show `places of the dead: ` taken )
    ( show `the dead are gone: ` + + ( pktable_state_of t ( key 5 ) ) ( pktable_state_of t ( key 77 ) ) ( pktable_state_of t ( key 8000 ) ) )
    ( show `the one that came back is: ` ( pktable_state_of t ( key 4000 ) ) )
    ( show `the new one is: ` ( pktable_state_of t ( key 100002 ) ) )

    // A suspect that dies frees its place too.
    ( pktable_suspect t ( key 9 ) 0 )
    : ( Vec PkMember ) dead ( pktable_sweep t 1000000 )
    ( show `swept: ` ( vec_len [PkMember] dead ) )
    ( nurl_println ? ( put t 200000 0 1 ) `its place is taken` `NO place` )
    ( nurl_println ? ( pktable_apply two ( vec_zeroed [u] + PK_MAX_KEY 1 ) 0 1 0 ) `a long name was TAKEN` `a long name: no member` )
    ( nurl_println ? ( put two 50 3 1 ) `a fourth state was TAKEN` `a fourth state: no member` )

    // 40 members, 6 at a time: seven messages tell of all.
    : PkMemberTable small ( pktable_new me 1000 5000 3 8 )
    = k 0
    ~ < k 40 { ( put small k 0 1 ) = k + k 1 }
    : PkMemberTable heard ( pktable_new ( key 999999 ) 1000 5000 3 8 )
    : ~ i round 0
    ~ < round 7 {
        : ( Vec PkMember ) told ( pktable_gossip small 6 )
        ~ m told { ( pktable_apply heard . m pubkey . m state . m incarnation 0 ) }
        = round + round 1
    }
    ( show `heard of: ` ( pktable_count heard ) )
    ^ 0
}
