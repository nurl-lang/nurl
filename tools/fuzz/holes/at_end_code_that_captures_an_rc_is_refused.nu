// at_end_code_that_captures_an_rc_is_refused: `at_end` runs its closure on a thread of its own after a signal, beside the thread that still counts the same Rc
// main fcc628d8: accepted (the two counts race: heap-use-after-free under a signal).
// map: §6.5 | A3 | rejected | - | what `at_end` is given stands in an Arc, so it is held to what crosses a thread (AGORA-1761)
$ `stdlib/std/at_end.nu`
$ `stdlib/std/rc.nu`

@ churn ( Rc i ) r i n → v { : ~ i k 0 ~ < k n { : ( Rc i ) _c ( rc_clone [i] r ) = k + k 1 } }

@ main → i {
    : ( Rc i ) r ( rc_new [i] 5 )
    : AtEnd _e ( at_end \ → v { ( churn r 20000 ) } )
    ( churn r 20000 )
    ^ 0
}
