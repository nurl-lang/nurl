// local_a_block_ends_in_put_into_a_literal_runs_clean: `@ G { { : H l ( mkh 1 )
// l } 1 }`: the literal and the block's local released one value (AGORA-1518).
// map: §1, §7.6 | A2 | runs-clean | - | a block's own local, the block's value, moves into the field
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ f b c → i { : G g @ G { { : H l ( mkh ? c 1 2 ) l } 1 } ^ . . g f n }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
