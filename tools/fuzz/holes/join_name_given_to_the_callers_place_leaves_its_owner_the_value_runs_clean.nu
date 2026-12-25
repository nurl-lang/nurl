// join_name_given_to_the_callers_place_leaves_its_owner_the_value_runs_clean: `= o a`, `o` an `inout` parameter and `a` a join's name that only borrows from `e`, moved the value of `e` into the caller's binding.
// Closed (AGORA-1835): the caller's place is given a copy, as a field is (__jpb_settle_store).
// main f6dc9879f: heap-use-after-free at the read of `e` once `o` has another value (ASan).
// map: §7.6 | A2 | runs-clean | - | a name that only borrows gives nothing away when it is stored
$ `stdlib/core/string.nu`

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ f inout String o b c → i {
    : String e ( text 1 )
    ? T {
        : String a ? c e e
        = o a
    } {}
    = o ( text 2 )
    ^ ( string_len e )
}

@ main → i { : ~ String z ( text 9 ) ( nurl_println_int ( f z T ) ) ^ 0 }
