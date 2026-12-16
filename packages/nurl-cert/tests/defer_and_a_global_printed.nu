// (AGORA-1187) A `defer` at a function's top level that prints a literal:
// its block in place before each `ret` it reaches and at the function's end
// (an early return runs it too). A global's text printed (static text), and
// a match whose one arm is `_` (that arm's block, no test). Every function
// proved.

: s BANNER `deferred demo\n`

@ step i n → i {
    ; { ( puts `step done\n` ) }
    ? < n 0 { ^ 0 } {}
    ^ + n 1
}

@ main → i {
    ( puts BANNER )
    : ?i r @ ?i { T ( step 2 ) }
    ?? r {
        _ → ( puts `matched\n` )
    }
    ^ - ( step 4 ) 5
}
