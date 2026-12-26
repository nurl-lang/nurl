// payload_read_by_its_number_alone_in_a_block_pushed_refused: `( vec_push [H] y { . q 1 } )`, `q` an option and `H` with a `% Drop` and no copy. The Vec got the payload and `q` kept it: released twice. `( vec_push [H] y . q 1 )` was refused.
// Closed: a block that ends in a payload read by its number lends it, as the read alone does.
// AGORA-1897. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a payload with no copy read by its number at the end of a block, taken over by a keeper: released twice
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ main → i {
    : ~ ? H q @ ?H { T ( mk 1 ) }
    : ( Vec H ) y ( vec_new [H] )
    ( vec_push [H] y { . q 1 } )
    ^ - ( string_len . ( vec_at [H] y 0 ) t ) 31
}
