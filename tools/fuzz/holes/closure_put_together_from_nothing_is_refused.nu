// closure_put_together_from_nothing_is_refused: a call of it jumped to address 0.
// map: §6.2 | A2 | rejected | - | AGORA-1566

@ main → i {
    : ( @ i ) e @ ( @ i ) {}
    ^ ( e )
}
