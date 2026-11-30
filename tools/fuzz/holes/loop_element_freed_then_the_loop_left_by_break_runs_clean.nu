// loop_element_freed_then_the_loop_left_by_break_runs_clean: AGORA-1060 — `~ x t { ? … { ( string_free x ) break } {} }`: the element released in its slot, the loop left; `t` drops what is left in it
// Control for AGORA-1060: a loop that releases its element takes its container over (AGORA-1073); the slot holds a zero handle, which `t`'s drop releases nothing of. nurl-cert reads the element as given a fresh empty buffer after its release (TRANSLATION_TRUST.md).
// map: §2.5 | A2 | runs-clean | - | AGORA-1060: a loop element released in its slot, then the loop left by `break`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ( Vec String ) t ( vec_new [String] )
    ( vec_push [String] t ( string_from `first string, long enough for a heap buffer` ) )
    ( vec_push [String] t ( string_from `second string, long enough for a heap buffer` ) )
    ( vec_push [String] t ( string_from `third string, long enough for a heap buffer` ) )
    : ~ i n 0
    ~ x t {
        = n + n 1
        ? == n 2 { ( string_free x ) break } {}
    }
    ^ 0
}
