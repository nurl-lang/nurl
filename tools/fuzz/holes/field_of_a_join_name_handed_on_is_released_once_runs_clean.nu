// field_of_a_join_name_handed_on_is_released_once_runs_clean: `( eat . a s )`, `a` a join's name: the field left `a`, and the owner the join took `a` from released it once more.
// Closed (AGORA-1835): a struct whose part has left is the name's for good (__jpb_settle_part).
// main f6dc9879f: the owner's drop frees the field again (ASan).
// map: §7.6 | A2 | runs-clean | - | a field taken out is released by what took it, and by nothing else
$ `stdlib/core/string.nu`

: W { String s String t }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ f b c → i {
    : W e @ W { ( text 1 ) ( text 2 ) }
    : W g @ W { ( text 3 ) ( text 4 ) }
    : ~ i k 0
    ? T {
        : W a ? c e g
        = k ( eat . a s )
    } {}
    ^ k
}

@ main → i { ( nurl_println_int ( f T ) ) ^ 0 }
