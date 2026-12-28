// a body ends in a `?` whose arms are closures: each arm released the closure it handed on (AGORA-1953).
// map: §7.5 | A2 | runs-clean | - | a closure an arm of a join makes is the join's to hand on wherever the join's value is taken
@ pick i g → ( @ i ) {
    ? > g 0 \ → i { ^ + g 40 } \ → i { ^ g }
}

@ main → i {
    : ( @ i ) c ( pick 2 )
    ^ - ( c ) 42
}
