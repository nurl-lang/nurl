// hashmap_churn_keeps_capacity.nu — a HashMap whose entries come and go
// at a constant count keeps its capacity: a resize clears the tombstones
// at the same size when the live entries fill at most half the table,
// and doubles only when they need it (a cache's index, a connection
// table). Before, every resize doubled, and 100 000 short-lived keys with
// at most ten alive grew the table to 262 144 slots.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`

@ main → i {
    : ( HashMap i i ) m ( map_new [i i] )
    : ( @ i i ) hf \ i k → i { ^ * k 2654435761 }
    : ( @ b i i ) ef \ i a i b → b { ^ == a b }
    : ~ i k 0
    ~ < k 100000 {
        : ?i _a ( map_set [i i] m k k hf ef )
        ? >= k 10 { : ?i _r ( map_remove [i i] m - k 10 hf ef ) } {}
        = k + k 1
    }
    ( nurl_print `live: ` )
    ( nurl_println_int ( map_len [i i] m ) )
    : i cap ( map_cap [i i] m )
    ( nurl_println ? <= cap 64 `capacity: stays small` `capacity: grew` )
    // …and a map that does grow still doubles as it fills
    : ( HashMap i i ) g ( map_new [i i] )
    = k 0
    ~ < k 1000 { : ?i _b ( map_set [i i] g k k hf ef ) = k + k 1 }
    ( nurl_print `grown: ` )
    ( nurl_println_int ( map_len [i i] g ) )
    ( nurl_println ? & >= ( map_cap [i i] g ) 1334 <= ( map_cap [i i] g ) 2048 `capacity: doubled to hold them` `capacity: wrong` )
    ^ 0
}
