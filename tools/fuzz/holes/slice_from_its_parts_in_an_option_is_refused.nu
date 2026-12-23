// slice_from_its_parts_in_an_option_is_refused: AGORA-1566, found by hand.
// map: §6.1 | A1 | rejected | - | the same as the payload of an option
@ main → i {
    : [i v [i | 1 2 3]
    : ?[i o @ ?[i { T @ [i { . v ptr 100000 } }
    : i k 50000
    ^ ?? o { T s → . s k F → 0 }
}
