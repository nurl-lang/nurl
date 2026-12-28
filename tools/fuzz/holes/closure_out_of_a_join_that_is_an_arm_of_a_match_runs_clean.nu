// the arm of a `??` is a `?` whose arms are closures (AGORA-1953).
// map: §7.5 | A2 | runs-clean | - | a join that is the whole arm of a join hands its closure on where that one's value is taken
@ pick ? i o i g → ( @ i ) {
    ^ ?? o { T k → ? > g 0 \ → i { ^ + k 40 } \ → i { ^ k } F → \ → i { ^ g } }
}

@ main → i {
    : ( @ i ) c ( pick @ ?i { T 2 } 1 )
    ^ - ( c ) 42
}
