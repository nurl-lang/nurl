// sink_option_moved_by_a_block_read_after_a_new_value_refused: `= z { a }  = z ( mk )  ( us a )`, `a` a `sink ?String`.
// Closed: the block moved `a` into `z`, the new value released it, and `a` was read after. A local `a` was refused.
// AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | an `=` given a block that ends in an option's name moves the option, a `sink` parameter too
$ `stdlib/core/string.nu`

@ mk i n → ?String { ^ @ ?String { T ( string_from ? == n 1 `a text long enough for the heap` `another text of that kind` ) } }

@ us ? String x → i { ^ ?? x { T q → ( string_len q ) F → -1 } }

@ f sink ? String a → i {
    : ~ ? String z ( mk 2 )
    = z { a }
    : i r ( us z )
    = z ( mk 1 )
    ^ + r ( us a )
}

@ main → i { ( nurl_println_int ( f ( mk 1 ) ) ) ^ 0 }
