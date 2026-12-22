// map: §7.6 | A2 | rejected | - | AGORA-1506: `: D z . xs k  ( eat z )` with D a type that has a `% Drop`: the slice drops it as well
$ `stdlib/core/string.nu`

: D { String q i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

@ eat sink D a → i { ^ . a n }

@ main → i {
    : i k 0
    : [D xs [D | @ D { ( string_from `text that is long enough` ) 7 }]
    : D z . xs k
    ( nurl_println_int ( eat z ) )
    ^ 0
}
