// string_of_a_call_or_the_temporary_it_was_handed_runs_clean: AGORA-2267 guard — the String that `g` answers is the one it is handed on some calls. Handed a temporary, the name takes it over on those calls, and it is released at once only on the others: nothing is read after its end and nothing is lost.
// The same with raw text, which takes nothing over, is refused: text_of_a_call_or_its_argument_read_after_the_temporary_it_was_handed.
// map: §6.5 | A2 | runs-clean | - | guard: a String answered per call, the temporary it was handed taken over by the name on the calls that hand it back
$ `stdlib/core/string.nu`

@ g String x i k → String { ? > k 3 { ^ ( string_from `new` ) } {} ^ x }

@ main → i {
    : String t ( g ( string_from `ab` ) 0 )
    : String u ( g ( string_from `ab` ) 9 )
    ^ - + ( string_len t ) ( string_len u ) 5
}
