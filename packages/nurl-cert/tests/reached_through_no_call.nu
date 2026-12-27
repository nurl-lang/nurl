// AGORA-1870: functions that `main` reaches and no call in its body names:
// from a `% Drop` body, a generic handle's hook, a `dyn` impl, a closure
// held in a struct, a global made at start, and a library generic that is
// handed a hash and an equality. Each one is kept; `never` alone is not.
$ `stdlib/core/string.nu`
$ `stdlib/std/channel.nu`
$ `stdlib/std/hashmap.nu`

: Key { i a i b }
: W { i n }
: Kit [T] { T held i n }
: Op { ( @ i i ) f }
: Sq { i s }

% Shape [T] { @ area T self → i }

@ at_the_end i n → v { ( nurl_println_int / 100 n ) }

% Drop W { @ drop W w → v { ( at_the_end . w n ) } }

@ of_a_kit i n → v { ( nurl_println_int n ) }

@ Kit_drop [T] sink ( Kit T ) k → v { ( of_a_kit . k n ) }

@ from_dyn i x → i { ^ * x x }

% Shape Sq { @ area Sq q → i { ^ ( from_dyn . q s ) } }

@ from_held i x → i { ^ + x 1 }

@ from_init ( Channel i ) c → v { ( nurl_println_int 2 ) }

@ make → ( Channel i ) {
    : ( Channel i ) c ( chan_new [i] )
    ( from_init c )
    ^ c
}

: ( Channel i ) g ( make )

@ from_hash Key k → i { ^ + . k a . k b }

@ from_eq Key x Key y → b { ^ & == . x a . y a == . x b . y b }

@ never i x → i { ^ x }

@ main → i {
    : W w @ W { 3 }
    : ( Kit i ) kit @ ( Kit i ) { 1 2 }
    : %Shape sh ( dyn Shape @ Sq { 4 } )
    ( nurl_println_int ( area sh ) )
    : Op o @ Op { \ i x → i { ^ ( from_held x ) } }
    : ( @ i i ) held . o f
    ( nurl_println_int ( held 3 ) )
    : ( HashMap Key i ) m ( map_new [Key i] )
    : ?i _was ( map_set [Key i] m @ Key { 1 2 } 5 \ Key k → i { ^ ( from_hash k ) } \ Key x Key y → b { ^ ( from_eq x y ) } )
    ^ 0
}
