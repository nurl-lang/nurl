// join_that_may_change_lends_a_sink_parameter_runs_clean: `: ~ String a ? c e ( text 3 )` took a `sink` parameter `e` for good, where it only lends a local.
// Closed (AGORA-1835): only a join that is handed back or bound for good moves the parameter out (mem_arm_hown0).
// main f6dc9879f: heap-use-after-free at `( eat e )` (ASan).
// map: §7.6 | A2 | runs-clean | - | a `: ~` name of a join borrows what its arms name
$ `stdlib/core/string.nu`

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ f sink String e b c → i {
    : ~ i k 0
    ? T {
        : ~ String a ? c e ( text 3 )
        = k ( string_len a )
    } {}
    ^ + k ( eat e )
}

@ main → i { ( nurl_println_int ( f ( text 1 ) T ) ) ^ 0 }
