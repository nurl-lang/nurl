// payload_of_an_enum_named_in_a_join_and_read_after_runs_clean: `?? ( mke ) { V a → … ? c a ( mk 2 ) … a … }`: a join that names an enum's payload lends it, as it does any name bound outside it
// main a089adc5d: the join took the payload out of the enum, and what was given the join released it before `a` was read: use after free.
// map: §7.6 | B | runs-clean | - | AGORA-1838: an enum's payload selected by a join and read after it
$ `stdlib/core/string.nu`

: B { String f i k }
: | E { V String W i }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ mke i n → E { ^ @ E { V ( mk n ) } }

@ usb B x → i { ^ ( string_len . x f ) }

@ h1 b c → i {
    ?? ( mke 1 ) { V a → { : i r ( usb @ B { ? c a ( mk 2 ) 1 } ) ^ + r ( string_len a ) } W n → { ^ n } }
}

@ h2 b c → i {
    : E e @ E { V ( mk 1 ) }
    ?? e { V a → { : ~ String z ( mk 5 ) = z ? c a ( mk 2 ) = z ( mk 8 ) ^ + ( string_len z ) ( string_len a ) } W n → { ^ n } }
}

@ both b c → i { ^ + ( h1 c ) ( h2 c ) }

@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    ( check == + ( both T ) ( both F ) 248 `the values read` )
    ^ 0
}
