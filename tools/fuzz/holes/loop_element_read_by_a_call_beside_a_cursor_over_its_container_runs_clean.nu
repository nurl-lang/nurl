// loop_element_read_by_a_call_beside_a_cursor_over_its_container_runs_clean: AGORA-1009 — `: ~ c vv  ~ r vv { ( look r ) }` with `c` read after the loop: a callee that only reads the element changes nothing
// The shape the fix must keep: the certificate's translation hands a loop's element over (A2's withElem) only where the body changes it; a read through a call leaves the loop's view, and the cursor over the container stays live (review of github#2410).
// main 3e9ddf38: runs clean.
// map: §2.5 | A2 | runs-clean | - | AGORA-1009: a loop element read by a call, a cursor over the container read after the loop
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ look ( Vec String ) v → i { ^ ( vec_len [String] v ) }

@ main → i {
    : ( Vec ( Vec String ) ) vv ( vec_new [( Vec String )] )
    : ~ ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `a string long enough for a heap buffer here` ) )
    ( vec_push [( Vec String )] vv t )
    : ~ ( Vec ( Vec String ) ) c vv
    : ~ i n 0
    ~ r vv { = n + n ( look r ) }
    ( nurl_println_int + n ( vec_len [( Vec String )] c ) )
    ^ 0
}
