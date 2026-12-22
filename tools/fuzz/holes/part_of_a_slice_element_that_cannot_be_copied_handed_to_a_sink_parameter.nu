// map: §7.6 | A2 | rejected | - | AGORA-1506: `: D z . . xs k d  ( eat z )` with D a type that has a `% Drop`: the slice drops it as well
$ `stdlib/core/string.nu`

: D { String q i n }

% Drop D { @ drop sink D d → v { ( nurl_println_int . d n ) } }

: W { D d String t }

@ eat sink D a → i { ^ . a n }

@ main → i {
    : i k 0
    : [W xs [W | @ W { @ D { ( string_from `text that is long enough` ) 7 } ( string_from `more` ) }]
    : D z . . xs k d
    ( nurl_println_int ( eat z ) )
    ^ 0
}
