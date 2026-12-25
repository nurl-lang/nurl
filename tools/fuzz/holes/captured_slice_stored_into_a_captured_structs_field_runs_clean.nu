// captured_slice_stored_into_a_captured_structs_field_runs_clean: `\ → i { = . h f z ^ . h n }`, z a captured slice: the field is given a copy, and its old slice is released
// main ec5b67431: leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1554: a captured slice stored into a field of a captured struct
$ `stdlib/core/string.nu`

: W { [String f i n }
@ st i k → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int k ) ) ) }
@ mk i k → [String { ^ [String | ( st k ) ( st 2 )] }
@ main → i {
    : ~ [String z ( mk 3 )
    : ~ W h @ W { ( mk 8 ) 1 }
    : ( @ i ) g \ → i { = . h f z ^ . h n }
    ( nurl_println_int ( g ) )
    ^ 0
}
