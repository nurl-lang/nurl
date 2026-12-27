// mutable_name_of_a_block_of_a_payload_read_by_its_number_given_away_refused: `: H a . q 1  : ~ H z { a }  ( eat z )`, `q` an option that keeps its payload.
// Closed: `eat` released the payload, and so did `q`. `: ~ H z a` was refused.
// AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a `: ~` name of a block that ends in a name of a payload lends the payload, as one of the name alone
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ eat sink H x → i { ^ . x n }

@ main → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    : H a . q 1
    : ~ H z { a }
    ( nurl_println_int ( eat z ) )
    ^ 0
}
