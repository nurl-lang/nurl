// name_made_by_a_block_pushed_then_the_block_s_name_read_refused: `: String z { a }`, `z` pushed to a Vec that ends, then `a` read.
// Closed: the push moved the value `a` names, which the Vec released. `: String z a` was refused. AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | `: z { a }` given to a callee that keeps it gives `a` away, as `: z a` does
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ f sink String a → i {
    : String z { a }
    {
        : ( Vec String ) y ( vec_new [String] )
        ( vec_push [String] y z )
    }
    ^ ( string_len a )
}

@ main → i { ( nurl_println_int ( f ( st 1 ) ) ) ^ 0 }
