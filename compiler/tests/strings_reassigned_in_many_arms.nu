// strings_reassigned_in_many_arms.nu — a String given a new value in
// many arms of one function, and capturing closures handed to a `sink`
// (AGORA-1345). Each `?`'s value is a temporary that lends the String; it
// is gone at its drop, so the loans a later write ends are the ones some
// value still holds, and the set of ended loans stays short. A closure's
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
    ( nurl_println_int ( arms 30 ) )
    ^ 0
}
