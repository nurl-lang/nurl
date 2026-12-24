// returned_binding_lent_a_local_s_field_or_a_parameter_s_by_path_runs_clean: `= r . w s` on one path (`w` of this function), `= r . p s` on another (`p` a parameter), then `^ r`
// On main c2d72a573 `^ r` went by the last `=` compiled, a parameter's field the caller keeps, and handed back `w`'s string, which the return released: heap-use-after-free.
// map: §7.6 | A1 | runs-clean | - | AGORA-1508: the value handed back is told by the binding's flag, not by its last assignment
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

: W { String s i n }

@ eat sink String a → i { ^ ( string_len a ) }

@ pick W p i c → String {
    : W w @ W { ( mk 1 ) 1 }
    : ~ String r ( mk 9 )
    ? == c 1 { = r . w s } {}
    ? == c 2 { = r . p s } {}
    ^ r
}

@ main → i {
    : W q @ W { ( mk 5 ) 1 }
    : ~ i k 0
    ~ < k 4 {
        : String a ( pick q k )
        ( nurl_println ( string_data a ) )
        = k + k 1
    }
    ( nurl_println ( string_data . q s ) )
    ^ 0
}
