// strings_reassigned_in_many_arms.nu — a String given a new value in
// many arms of one function, and capturing closures handed to a `sink`
// (AGORA-1345). Each `?`'s value is a temporary that lends the String; it
// is gone at its drop, so the loans a later write ends are the ones some
// value still holds, and the set of ended loans stays short: eighty arms,
// past DD_KEEP_MIN, so a write's batch is cut to them. A closure's
// captured loans are marks on the loans, not a set copied per closure.
// Each String and each environment is released once.

$ `stdlib/core/string.nu`

@ take sink ( @ i i ) f → i { ^ ( f 1 ) }

@ named i k → String {
    : String q ( string_from `n` )
    ( string_push_int q k )
    ^ q
}

@ arms i seed → i {
    : ~ String a ( string_from `start` )
    : ~ i c seed
    ? > c 0 { = a ( named 0 ) } { = c + c 1 }
    ? > c 1 { = a ( named 1 ) } { = c + c 1 }
    ? > c 2 { = a ( named 2 ) } { = c + c 1 }
    ? > c 3 { = a ( named 3 ) } { = c + c 1 }
    ? > c 4 { = a ( named 4 ) } { = c + c 1 }
    ? > c 5 { = a ( named 5 ) } { = c + c 1 }
    ? > c 6 { = a ( named 6 ) } { = c + c 1 }
    ? > c 7 { = a ( named 7 ) } { = c + c 1 }
    ? > c 8 { = a ( named 8 ) } { = c + c 1 }
    ? > c 9 { = a ( named 9 ) } { = c + c 1 }
    ? > c 10 { = a ( named 10 ) } { = c + c 1 }
    ? > c 11 { = a ( named 11 ) } { = c + c 1 }
    ? > c 12 { = a ( named 12 ) } { = c + c 1 }
    ? > c 13 { = a ( named 13 ) } { = c + c 1 }
    ? > c 14 { = a ( named 14 ) } { = c + c 1 }
    ? > c 15 { = a ( named 15 ) } { = c + c 1 }
    ? > c 16 { = a ( named 16 ) } { = c + c 1 }
    ? > c 17 { = a ( named 17 ) } { = c + c 1 }
    ? > c 18 { = a ( named 18 ) } { = c + c 1 }
    ? > c 19 { = a ( named 19 ) } { = c + c 1 }
    ? > c 20 { = a ( named 20 ) } { = c + c 1 }
    ? > c 21 { = a ( named 21 ) } { = c + c 1 }
    ? > c 22 { = a ( named 22 ) } { = c + c 1 }
    ? > c 23 { = a ( named 23 ) } { = c + c 1 }
    ? > c 24 { = a ( named 24 ) } { = c + c 1 }
    ? > c 25 { = a ( named 25 ) } { = c + c 1 }
    ? > c 26 { = a ( named 26 ) } { = c + c 1 }
    ? > c 27 { = a ( named 27 ) } { = c + c 1 }
    ? > c 28 { = a ( named 28 ) } { = c + c 1 }
    ? > c 29 { = a ( named 29 ) } { = c + c 1 }
    ? > c 30 { = a ( named 30 ) } { = c + c 1 }
    ? > c 31 { = a ( named 31 ) } { = c + c 1 }
    ? > c 32 { = a ( named 32 ) } { = c + c 1 }
    ? > c 33 { = a ( named 33 ) } { = c + c 1 }
    ? > c 34 { = a ( named 34 ) } { = c + c 1 }
    ? > c 35 { = a ( named 35 ) } { = c + c 1 }
    ? > c 36 { = a ( named 36 ) } { = c + c 1 }
    ? > c 37 { = a ( named 37 ) } { = c + c 1 }
    ? > c 38 { = a ( named 38 ) } { = c + c 1 }
    ? > c 39 { = a ( named 39 ) } { = c + c 1 }
    ? > c 40 { = a ( named 40 ) } { = c + c 1 }
    ? > c 41 { = a ( named 41 ) } { = c + c 1 }
    ? > c 42 { = a ( named 42 ) } { = c + c 1 }
    ? > c 43 { = a ( named 43 ) } { = c + c 1 }
    ? > c 44 { = a ( named 44 ) } { = c + c 1 }
    ? > c 45 { = a ( named 45 ) } { = c + c 1 }
    ? > c 46 { = a ( named 46 ) } { = c + c 1 }
    ? > c 47 { = a ( named 47 ) } { = c + c 1 }
    ? > c 48 { = a ( named 48 ) } { = c + c 1 }
    ? > c 49 { = a ( named 49 ) } { = c + c 1 }
    ? > c 50 { = a ( named 50 ) } { = c + c 1 }
    ? > c 51 { = a ( named 51 ) } { = c + c 1 }
    ? > c 52 { = a ( named 52 ) } { = c + c 1 }
    ? > c 53 { = a ( named 53 ) } { = c + c 1 }
    ? > c 54 { = a ( named 54 ) } { = c + c 1 }
    ? > c 55 { = a ( named 55 ) } { = c + c 1 }
    ? > c 56 { = a ( named 56 ) } { = c + c 1 }
    ? > c 57 { = a ( named 57 ) } { = c + c 1 }
    ? > c 58 { = a ( named 58 ) } { = c + c 1 }
    ? > c 59 { = a ( named 59 ) } { = c + c 1 }
    ? > c 60 { = a ( named 60 ) } { = c + c 1 }
    ? > c 61 { = a ( named 61 ) } { = c + c 1 }
    ? > c 62 { = a ( named 62 ) } { = c + c 1 }
    ? > c 63 { = a ( named 63 ) } { = c + c 1 }
    ? > c 64 { = a ( named 64 ) } { = c + c 1 }
    ? > c 65 { = a ( named 65 ) } { = c + c 1 }
    ? > c 66 { = a ( named 66 ) } { = c + c 1 }
    ? > c 67 { = a ( named 67 ) } { = c + c 1 }
    ? > c 68 { = a ( named 68 ) } { = c + c 1 }
    ? > c 69 { = a ( named 69 ) } { = c + c 1 }
    ? > c 70 { = a ( named 70 ) } { = c + c 1 }
    ? > c 71 { = a ( named 71 ) } { = c + c 1 }
    ? > c 72 { = a ( named 72 ) } { = c + c 1 }
    ? > c 73 { = a ( named 73 ) } { = c + c 1 }
    ? > c 74 { = a ( named 74 ) } { = c + c 1 }
    ? > c 75 { = a ( named 75 ) } { = c + c 1 }
    ? > c 76 { = a ( named 76 ) } { = c + c 1 }
    ? > c 77 { = a ( named 77 ) } { = c + c 1 }
    ? > c 78 { = a ( named 78 ) } { = c + c 1 }
    ? > c 79 { = a ( named 79 ) } { = c + c 1 }
    : String s ( string_from `abc` )
    : ~ i t 0
    : ( @ i i ) f0 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f0 )
    : ( @ i i ) f1 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f1 )
    : ( @ i i ) f2 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f2 )
    : ( @ i i ) f3 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f3 )
    : ( @ i i ) f4 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f4 )
    : ( @ i i ) f5 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f5 )
    : ( @ i i ) f6 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f6 )
    : ( @ i i ) f7 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f7 )
    : ( @ i i ) f8 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f8 )
    : ( @ i i ) f9 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f9 )
    : ( @ i i ) f10 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f10 )
    : ( @ i i ) f11 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f11 )
    : ( @ i i ) f12 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f12 )
    : ( @ i i ) f13 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f13 )
    : ( @ i i ) f14 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f14 )
    : ( @ i i ) f15 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f15 )
    : ( @ i i ) f16 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f16 )
    : ( @ i i ) f17 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f17 )
    : ( @ i i ) f18 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f18 )
    : ( @ i i ) f19 \ i x → i { ^ + x ( string_len s ) }
    = t + t ( take f19 )
    ( nurl_println ( string_data a ) )
    ^ + + t c ( string_len a )
}

@ main → i {
    ( nurl_println_int ( arms 0 ) )
    ( nurl_println_int ( arms 7 ) )
    ( nurl_println_int ( arms 90 ) )
    ^ 0
}
