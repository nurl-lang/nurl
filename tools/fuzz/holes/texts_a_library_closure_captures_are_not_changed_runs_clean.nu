// texts_a_library_closure_captures_are_not_changed_runs_clean: metric_counter, whose closure over a shared registry captures the caller's two raw texts, given two views of one Vec's Strings
// Library code with a shared handle in hand may change what is shared through a capture; a raw text holds no handle.
// main fde34cd1: refused, "argument 2 is handed over to be changed ('inout'), and argument 3 reaches it too".
// map: §2.4 | A2 | runs-clean | - | AGORA-1791: a captured raw text is not taken for changed
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/metric.nu`

@ main → i {
    : ( Vec String ) w ( vec_new [String] )
    ( vec_push [String] w ( string_from `a name long enough for the heap` ) )
    ( vec_push [String] w ( string_from `By` ) )
    : s name ( string_data ( vec_at [String] w 0 ) )
    : s unit ( string_data ( vec_at [String] w 1 ) )
    : Metric m ( metric_counter 0 name unit `what it counts` )
    ( metric_add m 1 )
    ( nurl_println name )
    ^ 0
}
