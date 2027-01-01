// text_of_a_call_or_its_argument_read_after_the_temporary_it_was_handed: AGORA-2267 — the text that `g` answers is its argument's on some calls and its own on others. Handed a temporary, its answer is read here after the temporary is released.
// nurlc refuses it where the call is bound. nurl-cert takes such an answer for a view of what `lkind` names, so that it refuses the release by itself (certify --core-only).
// map: §6.5 | A2 | rejected | - | text answered per call, out of a temporary on some calls, read after the temporary's release
$ `stdlib/core/string.nu`

@ g String x i k → s { ? > k 3 { ^ ( nurl_str_int k ) } {} ^ ( string_data x ) }

@ main → i {
    : s t ( g ( string_from `ab` ) 0 )
    ^ - ( nurl_str_len t ) 2
}
