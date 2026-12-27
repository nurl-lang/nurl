// owner_behind_two_mutable_names_read_after_it_was_given_away_refused: `: ~ ?H a o  ? c { = a ( mko 2 ) } {}  : ~ ?H w o  = w a  : ?H z w  ( eato z )  ( uso o )`.
// Closed: where `a` was still `o`, `eato` released it, and `o` was read after. With one name less it was refused.
// AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | the owner a second name stands for goes with it, by way of a name that is it on some runs only
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ eat sink H x → i { ^ . x n }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ uso ? H x → i { ^ ?? x { T q → ( us q ) F → -1 } }

@ eato sink ? H x → i { ^ ?? x { T q → . q n F → -1 } }

@ f b c → i {
    : ~ ? H o ( mko 1 )
    : ~ ? H a o
    ? c { = a ( mko 2 ) } {}
    : ~ ? H w o
    = w a
    : ?H z w
    : i r ( eato z )
    ^ + r ( uso o )
}

@ main → i { ( nurl_println_int ( f F ) ) ^ 0 }
