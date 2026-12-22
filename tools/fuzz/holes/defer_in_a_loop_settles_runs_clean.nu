// defer_in_a_loop_settles_runs_clean: a `;` inside a `~ cond` loop and one inside a `~ x C` loop, each over a String bound before the loop. A `;` is armed once, whatever the number of rounds (MEMORY.md §7.1), so the check of the loop settles.
// AGORA-1448: check.py armed the block anew in each round, and a loop checked until a round adds nothing never ended.
// map: §7.1 | A2 | runs-clean | - | AGORA-1448: a `;` in a loop is one block however many rounds meet it, and the loop's check ends
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ by_count i n → v {
    : String s ( string_from `once, after the counted loop, long enough for the heap` )
    : ~ i k 0
    ~ < k n {
        ; { ( nurl_println ( string_data s ) ) }
        = k + k 1
    }
}

@ by_element ( Vec i ) v → v {
    : String s ( string_from `once, after the loop over elements, long enough for the heap` )
    ~ x v {
        ? > x 1 { ; { ( nurl_println ( string_data s ) ) } } {}
    }
}

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 1 ) ( vec_push [i] v 2 ) ( vec_push [i] v 3 )
    ( by_count 3 )
    ( by_element v )
    ^ 0
}
