// join_name_given_out_before_its_owner_is_replaced_runs_clean: `= o a`, `a` a join's name of `m` that ends before `o`, and then `= m …`: `o` has the value that `m` had.
// Closed (AGORA-1835): a name that ends first gives its value on to what outlives it (__mem_udrop_bind_flag).
// A first form of that mend left the value with `m`: heap-use-after-free at the read of `o` (ASan).
// map: §7.6 | A2 | runs-clean | - | a value given to what outlives the name stays with it
$ `stdlib/core/string.nu`

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ f b c → i {
    : ~ String m ( text 1 )
    : ~ String o ( text 2 )
    ? T {
        : String a ? c m m
        = o a
        = m ( text 5 )
    } {}
    ^ + ( string_len m ) ( string_len o )
}

@ main → i { ( nurl_println_int ( f T ) ) ( nurl_println_int ( f F ) ) ^ 0 }
