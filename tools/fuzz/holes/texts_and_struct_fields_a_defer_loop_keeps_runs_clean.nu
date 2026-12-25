// texts_and_struct_fields_a_defer_loop_keeps_runs_clean: a round's raw text was freed under the reader the loop had parked, and a struct's owned slice was lost.
// map: §7.2 | A2 | runs-clean | - | AGORA-1813, beside AGORA-1775
$ `stdlib/core/string.nu`

: W { s v }

% Drop W { @ drop W w → v { ( nurl_println . w v ) } }

@ view String a → W { ^ @ W { ( string_data a ) } }

: SW { [W ws i k }
@ main → i {
    : ~ i n 0
    ~ < n 2 {
        : s a ( nurl_str_cat `text of ` ( nurl_str_int n ) )
        : W w @ W { a }
        : SW h @ SW { [W | @ W { a }] 1 }
        ; { ( nurl_println `defer` ) }
        = n + n 1
    }
    ^ 0
}
