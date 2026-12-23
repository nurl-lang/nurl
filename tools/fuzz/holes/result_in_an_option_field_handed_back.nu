// result_in_an_option_field_handed_back: a result neither side of which can be
// copied, read out of an option field of a local struct and handed back: the
// struct releases it on the way out.
// map: §7.6 | A2 | rejected | - | AGORA-1522: a result was no owner to the checker, and the caller was handed what the struct had released

$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: N { i n }

% Drop N { @ drop N h → v { ( nurl_print `gone too ` ) ( nurl_println_int . h n ) } }

: W { ? ! H N q i k }

@ made i n → !H N { ^ @ !H N { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ out → !H N {
    : W w @ W { @ ?!H N { T ( made 1 ) } 1 }
    ?? . w q { T a → { ^ a } F → { ^ ( made 4 ) } }
}

@ main → i {
    ?? ( out ) { T h → { ( nurl_println_int ( string_len . h t ) ) } F e → {} }
    ^ 0
}
