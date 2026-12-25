// join_name_stored_leaves_its_owner_the_value_runs_clean: `: String a ? c e f` took the value of `e`, which outlives it, so a store of `a` took it away for good and `e` read freed memory.
// Closed (AGORA-1835): what a join's name only borrows is given back to its owner at the binding (__jpb_leave_owner); a store copies it.
// main f6dc9879f: heap-use-after-free at the read of `e` (ASan).
// map: §7.6 | A2 | runs-clean | - | a name that only borrows gives nothing away when it is stored
$ `stdlib/core/string.nu`

: W { String s }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ f b c → i {
    : String e ( text 1 )
    : ~ i k 0
    ? T {
        : String a ? c e e
        : W r @ W { a }
        = k ( string_len . r s )
    } {}
    ^ + k ( string_len e )
}

@ main → i { ( nurl_println_int ( f T ) ) ^ 0 }
