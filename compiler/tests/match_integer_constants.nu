// An arm over an integer names a constant of the file by its name, or several
// values (AGORA-1540); a constant is computed from constants above it.
: i RED 1

: i BLUE + RED 1

: i GREEN << BLUE 1

: u16 PING 9

: u16 PONG | PING 0x100

: i LOW - -9223372036854775807 1

: ~ i seen 0

: | Shape { Dot Line i }

@ name i c → s { ^ ?? c { RED → `red` BLUE → `blue` LOW → `low` 7 | GREEN | -3 → `seven, green or minus three` _ → `other` } }

@ op u16 c → i { ^ ?? c { PING → 1 PONG | 0x0A → 2 _ → 3 } }

@ guarded i c i k → i { ^ ?? c { RED | BLUE ? > k 5 → 1 RED → 2 _ → 3 } }

@ tag i c → i { ^ ?? c { Dot → 1 Line → 2 _ → 3 } }

@ count i c → v { ?? c { RED | BLUE → { = seen + seen 1 } _ → {} } }

@ main → i {
    : [i cs [i | 1 2 4 7 -3 9 LOW]
    ~ c cs { ( nurl_println ( name c ) ) ( count c ) }
    ( nurl_println_int + + * ( op 9 ) 100 * ( op 0x109 ) 10 ( op 10 ) )
    ( nurl_println_int + + + * ( guarded 1 6 ) 1000 * ( guarded 1 5 ) 100 * ( guarded 2 6 ) 10 ( guarded 2 5 ) )
    ( nurl_println_int + * ( tag 0 ) 10 ( tag 1 ) )
    ( nurl_println_int seen )
    ^ 0
}
