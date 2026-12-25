// text_bound_in_an_arm_before_a_reader_with_a_destructor_runs_clean: an arm released its raw texts before its values with a destructor, which read them.
// map: §1 | A2 | runs-clean | - | AGORA-1813: a way out of a scope releases the last bound first across the kinds of owner
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

@ main → i {
    ? T {
        : s a ( nurl_str_cat `text of ` `its own` )
        : W w @ W { a }
    } {}
    : ~ i n 0
    ~ < n 2 {
        : s a ( nurl_str_cat `text of ` ( nurl_str_int n ) )
        : W w @ W { a }
        = n + n 1
        ? == n 1 { continue } {}
    }
    ^ 0
}
