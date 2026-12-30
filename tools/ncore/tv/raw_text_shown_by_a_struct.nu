// A raw text put into a struct's `s` field: the struct shows the text and its
// own slot releases it (docs/MEMORY.md §2.13), after the struct's destructor,
// which may read the field. An `unsafe` function that hands such a struct back
// hands the text over inside it, and releases nothing.
$ `stdlib/core/string.nu`

: W { s v i n }

% Drop W { @ drop W x → v { ( nurl_println . x v ) } }

@ shows i k → v {
    : s t ( nurl_str_cat `raw` ` text` )
    : W b @ W { t 1 }
    ( nurl_println `body` )
}

: Raw { s v i n }

// SAFETY: the text is the struct's from here on; let_go releases it.
unsafe @ hands_over → Raw {
    : s t ( nurl_str_cat `raw` ` text` )
    ^ @ Raw { t 1 }
}

// SAFETY: the text is W's from here on, and its drop releases it.
unsafe @ hands_over_an_owner → W {
    : s t ( nurl_str_cat `raw` ` text` )
    ^ @ W { t 1 }
}

// SAFETY: `h` holds the text hands_over made, and is let go once.
unsafe @ let_go Raw h → v { ( nurl_free # *v . h v ) }

@ main → i {
    ( shows 1 )
    : Raw h ( hands_over )
    ( nurl_println . h v )
    ( let_go h )
    : W w ( hands_over_an_owner )
    ( nurl_println . w v )
    ^ 0
}
