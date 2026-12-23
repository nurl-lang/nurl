// option_field_of_a_call_that_lends_given_away: `: ?String z . ( hof h ) f` with `hof` handing
// h back: z is lent, and a `sink` is given a copy.
// map: §7.6 | A2 | runs-clean | - | AGORA-1501: h's own value was given away, and h released it again

$ `stdlib/core/string.nu`

: H { ? String f i k }

@ eat sink ? String x → i { ^ 1 }

@ hof H h → H { ^ h }

@ main → i {
    : H h @ H { @ ?String { T ( string_from `a text of its own, long enough` ) } 1 }
    : ?String z . ( hof h ) f
    ( nurl_println_int ( eat z ) )
    ^ 0
}
