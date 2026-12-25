// number_kept_as_a_flag.nu — an integer kept where a `b` goes is whether it
// is not 0, as a condition reads it, whatever keeps it: a binding, an
// assignment, a field, an element, a payload, a cast (AGORA-1546). It was
// the integer's low bit: 2 was F. The bits of a hexadecimal number are a
// signed type's as well.

: S { b a i k }
: | E { One b Two }
: ~ b g F

// (A number the declared result holds is one of its type.)
@ byte → u { ^ 200 }

@ low → i8 { ^ -7 }

@ bit b v i n → i { ^ ? v n 0 }

@ kept i n → i {
    : ~ b w F
    = w n
    = g n
    : S s @ S { n 1 }
    : ~ S r @ S { F 1 }
    = . r a n
    : [b xs [b | n F]
    = . xs 1 n
    : ?b o @ ?b { T n }
    : !b i e @ !b i { T n }
    : E m @ E { One n }
    : u q # u n
    : b z q
    : ~ i t + ( bit w 1 ) ( bit g 2 )
    = t + t + ( bit . s a 4 ) ( bit . r a 8 )
    = t + t + ( bit . xs 0 16 ) ( bit . xs 1 32 )
    = t + t ?? o { T v → ( bit v 64 ) F → 0 }
    = t + t ?? e { T v → ( bit v 128 ) F _ → 0 }
    = t + t ?? m { One v → ( bit v 256 ) Two → 0 }
    ^ + t + ( bit z 512 ) ( bit # b n 1024 )
}

@ main → i {
    ( nurl_println_int ( kept 0 ) )
    ( nurl_println_int ( kept 1 ) )
    ( nurl_println_int ( kept 2 ) )
    // (256 is 0 as a `u`: the flag of that byte is F, 512 less.)
    ( nurl_println_int ( kept 256 ) )
    ( nurl_println_int ( kept -4 ) )
    : b one 1
    : b none 0
    ( nurl_println_int + ( bit one 1 ) ( bit none 2 ) )
    : i8 least 0xFF
    : i32 all 0xFFFFFFFF
    : u64 top 18446744073709551615
    ( nurl_println_int + # i least # i all )
    ( nurl_println_int # i >> top 63 )
    ( nurl_println_int + # i ( byte ) # i ( low ) )
    // (A constant goes by its value, whatever type it was given.)
    : ?i seven @ ?i { T # u64 7 }
    : [u small [u | # u64 7]
    ( nurl_println_int + ?? seven { T v → v F _ → 0 } # i . small 0 )
    ^ 0
}
