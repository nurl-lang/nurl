// raw_string_named_twice_in_a_value_block_handed_back_runs_clean: `: s e { : s t ( nurl_str_cat … ) : s w t  w }  ^ e`: the string leaves under its third name, as in the bare `: s t …  : s w t  ^ w` (agora #847, AGORA-1757).
// map: §2.13 | A2 | runs-clean | - | agora #847: a second name of a value block's raw string, handed back
$ `stdlib/core/string.nu`

@ f → s {
    : s e { : s t ( nurl_str_cat `a heap string long enough to be on the heap ` `for sure, and then some` ) : s w t w }
    ^ e
}

@ main → i { : s r ( f ) ( nurl_println r ) ^ 0 }
