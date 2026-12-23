// map: §7.6 | A2 | rejected | - | AGORA-1506: `( eat . xs k )` with D a type that has a `% Drop`: the slice drops it as well
$ `stdlib/core/string.nu`

: D { String q i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ eat sink D a → i { ^ . a n }

@ main → i {
    : i k 0
    : [D xs [D | @ D { ( string_from `text that is long enough` ) 7 }]
    ( nurl_println_int ( eat . xs k ) )
    ^ 0
}
