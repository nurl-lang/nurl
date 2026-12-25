// join_name_by_a_second_name_leaves_its_owner_the_value_runs_clean: `: String r a`, `a` a join's name that only borrows from `e`, released the value of `e` where `r` ended.
// Closed (AGORA-1835): a second name holds the value on the terms of the first (__jpb_same).
// main f6dc9879f: heap-use-after-free at the read of `e` (ASan).
// map: §7.6 | A2 | runs-clean | - | a second name of a borrow is a borrow
$ `stdlib/core/string.nu`

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ f b c → i {
    : String e ( text 1 )
    : ~ i k 0
    ? T {
        : String a ? c e e
        : ~ i j 0
        ~ < j 2 { : String r a = k + k ( string_len r ) = j + j 1 }
    } {}
    ^ + k ( string_len e )
}

@ main → i { ( nurl_println_int ( f T ) ) ^ 0 }
