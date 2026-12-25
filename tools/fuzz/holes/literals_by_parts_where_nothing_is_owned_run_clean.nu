// literals_by_parts_where_nothing_is_owned_run_clean: guard: the empty slice, a computed tag over a number, and a slice from its parts in `unsafe` code.
// map: §6.2 | A2 | runs-clean | - | AGORA-1566 guard

unsafe @ front [i v i n → [i { ^ @ [i { . v ptr n } }
@ opt b c → i { : ?i o @ ?i { c 5 } ^ ?? o { T x → x F → 0 } }
@ main → i {
    : [i e @ [i {}
    ( nurl_println_int + . e length ( opt T ) )
    ( nurl_println_int ( opt F ) )
    ^ 0
}
