// The cycle collector against a plain mark over the same graph: nodes are
// made, linked, unlinked and let go at random, across many runs that the
// threshold starts by itself, while the live graph grows and shrinks. A
// node that a held one reaches is never collected; after rc_collect no
// other is left.

$ `stdlib/core/io.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`

: Node { i id ( Vec ( Rc Node ) ) kids }

: World {
    // By a node's number: a weak handle, and the numbers it links to.
    ( Vec ( Weak Node ) ) weak
    ( Vec ( Vec i ) ) links
    // The nodes the program holds: handles, and their numbers.
    ( Vec ( Rc Node ) ) held
    ( Vec i ) names
    ( Vec i ) seed
}

// Take element k out; the last one gets its place.
@ take_out [A] ( Vec A ) v i k → v {
    ( vec_swap [A] v k - ( vec_len [A] v ) 1 )
    ?? ( vec_pop [A] v ) { T _x → {} F → {} }
}

@ below World w i n → i {
    : u64 x0 # u64 ( vec_at [i] . w seed 0 )
    : u64 x1 ^^ x0 << x0 13
    : u64 x2 ^^ x1 >> x1 7
    : u64 x ^^ x2 << x2 17
    ( vec_put [i] . w seed 0 # i x )
    ^ % # i >> x 1 n
}

@ make World w → v {
    : i id ( vec_len [( Weak Node )] . w weak )
    : ( Rc Node ) x ( rc_new [Node] @ Node { id ( vec_new [( Rc Node )] ) } )
    ( vec_push [( Weak Node )] . w weak ( rc_downgrade [Node] x ) )
    ( vec_push [( Vec i )] . w links ( vec_new [i] ) )
    ( vec_push [( Rc Node )] . w held x )
    ( vec_push [i] . w names id )
}

@ let_go World w i k → v {
    ( take_out [( Rc Node )] . w held k )
    ( take_out [i] . w names k )
}

// A step: a new node, a link between two held ones, a walk from a held node
// that holds the end too, a link cut, or a node let go.
@ step World w i grow → v {
    : i n ( vec_len [i] . w names )
    ? < n 2 { ( make w ) ^ } {}
    : i what ( below w 100 )
    ? < what grow { ( make w ) ^ } {}
    : i a ( below w n )
    ? < what 70 {
        : i b2 ( below w n )
        : ( Rc Node ) to ( rc_clone [Node] ( vec_at [( Rc Node )] . w held b2 ) )
        ( vec_push [( Rc Node )] . ( rc_get [Node] ( vec_at [( Rc Node )] . w held a ) ) kids to )
        ( vec_push [i] ( vec_at [( Vec i )] . w links ( vec_at [i] . w names a ) ) ( vec_at [i] . w names b2 ) )
        ^
    } {}
    : i from ( vec_at [i] . w names a )
    : i nk ( vec_len [i] ( vec_at [( Vec i )] . w links from ) )
    ? & < what 78 > nk 0 {
        : i k ( below w nk )
        : ( Rc Node ) kid ( rc_clone [Node] ( vec_at [( Rc Node )] . ( rc_get [Node] ( vec_at [( Rc Node )] . w held a ) ) kids k ) )
        ( vec_push [( Rc Node )] . w held kid )
        ( vec_push [i] . w names ( vec_at [i] ( vec_at [( Vec i )] . w links from ) k ) )
        ^
    } {}
    ? & < what 86 > nk 0 {
        : i k ( below w nk )
        ( take_out [( Rc Node )] . ( rc_get [Node] ( vec_at [( Rc Node )] . w held a ) ) kids k )
        ( take_out [i] ( vec_at [( Vec i )] . w links from ) k )
        ^
    } {}
    ( let_go w a )
}

@ reached World w → ( Vec b ) {
    : ( Vec b ) seen ( vec_new [b] )
    ~ _x . w weak { ( vec_push [b] seen F ) }
    : ( Vec i ) todo ( vec_clone [i] . w names )
    ~ > ( vec_len [i] todo ) 0 {
        ?? ( vec_pop [i] todo ) {
            T x → {
                ? ! ( vec_at [b] seen x ) {
                    ( vec_put [b] seen x T )
                    : ( Vec i ) out ( vec_at [( Vec i )] . w links x )
                    ~ y out { ( vec_push [i] todo y ) }
                } {}
            }
            F → {}
        }
    }
    ^ seen
}

// How many nodes are wrong: gone though reached, of another number, or,
// after a full collection, there though not reached.
@ wrong World w b full → i {
    : ( Vec b ) seen ( reached w )
    : ~ i bad 0
    : ~ i k 0
    ~ < k ( vec_len [b] seen ) {
        : b live ( vec_at [b] seen k )
        ?? ( weak_upgrade [Node] ( vec_at [( Weak Node )] . w weak k ) ) {
            T x → {
                ? != k . ( rc_get [Node] x ) id { = bad + bad 1 } {}
                ? & full ! live { = bad + bad 1 } {}
            }
            F → { ? live { = bad + bad 1 } {} }
        }
        = k + k 1
    }
    ^ bad
}

@ round i seed → i {
    : ( Vec i ) sv ( vec_new [i] )
    ( vec_push [i] sv seed )
    : World w @ World { ( vec_new [( Weak Node )] ) ( vec_new [( Vec i )] ) ( vec_new [( Rc Node )] ) ( vec_new [i] ) sv }
    : ~ i bad 0
    : ~ i phase 0
    ~ < phase 6 {
        // The graph grows, then shrinks, by turns.
        : i grow ? == 0 % phase 2 45 5
        : ~ i k 0
        ~ < k 20000 { ( step w grow ) = k + k 1 }
        = bad + bad ( wrong w F )
        ? > phase 2 { ( rc_collect ) = bad + bad ( wrong w T ) } {}
        = phase + phase 1
    }
    ~ > ( vec_len [i] . w names ) 0 { ( let_go w - ( vec_len [i] . w names ) 1 ) }
    ( rc_collect )
    ^ + bad ( wrong w T )
}

@ main → i {
    : ~ i seed 1
    ~ <= seed 4 {
        : i bad ( round * seed 0x9E3779B97F4A7C15 )
        ( nurl_print `round ` )
        ( nurl_print_int seed )
        ( nurl_print `: ` )
        ( nurl_print_int bad )
        ( nurl_print ` wrong\n` )
        = seed + seed 1
    }
    ^ 0
}
