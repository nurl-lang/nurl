// set_churn_keeps_capacity.nu — a Set whose elements come and go at a
// constant count keeps its capacity, as a HashMap does
// (hashmap_churn_keeps_capacity.nu): a rehash clears the tombstones at the
// same size when the live elements fill at most half the table, and doubles
// only when they need it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/set.nu`

@ main → i {
    : ( Set i ) st ( set_new [i] )
    : ( @ i i ) hf \ i k → i { ^ ( hash_int k ) }
    : ( @ b i i ) ef \ i a i b → b { ^ == a b }
    : ~ i k 0
    ~ < k 100000 {
        : b _a ( set_add [i] st k hf ef )
        ? >= k 10 { : b _r ( set_remove [i] st - k 10 hf ef ) } {}
        = k + k 1
    }
    ( nurl_print `live: ` )
    ( nurl_println_int ( set_len [i] st ) )
    ( nurl_println ? <= ( set_cap [i] st ) 64 `capacity: stays small` `capacity: grew` )
    // …an element that leaves and comes back takes its slot again, however
    // often: ten of sixteen slots stay in use
    : ( Set i ) same ( set_new [i] )
    = k 0
    ~ < k 10 { : b _s ( set_add [i] same k hf ef ) = k + k 1 }
    : i held ( set_cap [i] same )
    = k 0
    ~ < k 1000 { : b _r ( set_remove [i] same 3 hf ef ) : b _s ( set_add [i] same 3 hf ef ) = k + k 1 }
    ( nurl_println ? == ( set_cap [i] same ) held `capacity: the same` `capacity: grew` )
    // …and a set that does grow still doubles as it fills
    : ( Set i ) g ( set_new [i] )
    = k 0
    ~ < k 1000 { : b _b ( set_add [i] g k hf ef ) = k + k 1 }
    ( nurl_print `grown: ` )
    ( nurl_println_int ( set_len [i] g ) )
    ( nurl_println ? & >= ( set_cap [i] g ) 1334 <= ( set_cap [i] g ) 2048 `capacity: doubled to hold them` `capacity: wrong` )
    ^ 0
}
