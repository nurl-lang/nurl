// sink_option_given_to_its_own_second_name_read_after_the_block_refused: `{ : ~ ?String vv a  = vv a }  ( us a )`, `a` a `sink ?String`.
// Closed: the `=` moved `a` into `vv`, which the block released, and `a` was read after. AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | an `=` given a `sink` option moves it, into a name of its own value too
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ us ? String x → i { ^ ?? x { T q → ( string_len q ) F → 0 } }

@ f sink ? String a → i {
    {
        : ~ ? String vv a
        = vv a
    }
    ^ ( us a )
}

@ main → i { ( nurl_println_int ( f @ ?String { T ( st 1 ) } ) ) ^ 0 }
