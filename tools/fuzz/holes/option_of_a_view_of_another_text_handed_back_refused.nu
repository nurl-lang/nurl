// option_of_a_view_of_another_text_handed_back_refused: AGORA-2231 — the option in the literal views `u`, which this function releases, not the text beside it: the caller would read released memory.
// map: §7.6 | A2 | rejected | - | AGORA-2231: a view in an option handed back may not outlive what it views
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

@ mks i n → String { : ~ String s ( string_new ) ( string_push_int s n ) ( string_push_str s ` a text of its own, long enough` ) ^ s }

: Q { ? s o String text }

@ other i n → Q { : String u ( mks n ) : String t ( mks n ) : ?s o @ ?s { T ( string_data u ) } ^ @ Q { o t } }

@ main → i {
    : Q q ( other 1 )
    ?? . q o { T x → ( nurl_println x ) F → {} }
    ^ 0
}
