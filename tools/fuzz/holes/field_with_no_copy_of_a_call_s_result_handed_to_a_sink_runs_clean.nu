// field_with_no_copy_of_a_call_s_result_handed_to_a_sink_runs_clean: AGORA-1475: `: H x . ( mk ) o  ( eat x )`, H with a destructor and no copy, `mk` making a struct that holds one
// The call's result kept an owner that dropped the field `x` had handed on: a use after free. The field leaves the result, and the other fields go.
// map: §7.5 | A2 | runs-clean | - | AGORA-1475: a field with no copy read out of a call's result, bound and handed to a `sink`, was dropped with the result too
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ eat sink H h → i { ^ + . h n ( string_len . h t ) }

: L { String a H o ? H p String b i n }

@ mk → L { ^ @ L { ( string_from `first` ) ( mkh 1 ) @ ?H { T ( mkh 2 ) } ( string_from `last` ) 1 } }

@ whole → H { : H x . ( mk ) o ^ x }

@ main → i {
    : H x . ( mk ) o
    ( nurl_println_int ( eat x ) )
    ( nurl_println_int ( eat . ( mk ) o ) )
    ( nurl_println_int ( string_len . . ( mk ) o t ) )
    ?? . ( mk ) p { T q → { ( nurl_println_int ( eat q ) ) } F → {} }
    : ~ i k 0
    ~ < k 3 { : H y . ( mk ) o ? == k 1 { ( nurl_println_int ( eat y ) ) } {} = k + k 1 }
    : H z ( whole )
    ^ ? > ( string_len . z t ) 0 0 1
}
