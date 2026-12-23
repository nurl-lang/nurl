// cursor_over_one_payload_given_another_and_given_away: `: ~ H z x  ? c { = z w } {}` over the
// payloads of two options, H with a `% Drop`: z hands on the one it holds, and the
// other option releases its own.
// map: §7.6 | A2 | runs-clean | - | AGORA-1510: the payload that was given away was released by its option as well

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ . h n }

@ mko i n → ?H { ^ @ ?H { T ( mkh n ) } }

@ f b c → i {
    : ?H o ( mko 1 )
    : ?H p ( mko 2 )
    ?? o { T x → { ?? p { T w → { : ~ H z x ? c { = z w } {} ^ ( eat z ) } F → { ^ 0 } } } F → { ^ 0 } }
}

@ main → i { ( nurl_println_int + ( f T ) ( f F ) ) ^ 0 }
