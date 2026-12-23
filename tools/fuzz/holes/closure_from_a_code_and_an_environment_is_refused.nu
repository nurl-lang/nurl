// closure_from_a_code_and_an_environment_is_refused: AGORA-1566, found by hand.
// map: §6.1 | A1 | rejected | - | a closure put together in safe code; an empty one is a call of address 0
@ main → i {
    : ( @ i ) e @ ( @ i ) {}
    ^ ( e )
}
