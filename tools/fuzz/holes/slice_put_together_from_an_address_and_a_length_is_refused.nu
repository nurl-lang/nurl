// slice_put_together_from_an_address_and_a_length_is_refused: every index is checked against a length nobody vouches for: `= . w k 7` wrote 8 MB past the elements.
// map: §6.2 | A2 | rejected | - | AGORA-1566: a representation the compiler vouches for is made by its own form

@ main → i {
    : [i v [i | 1 2 3]
    : ~ [i w [i | 4 5 6]
    = w @ [i { . v ptr 1000000 }
    : i k 999999
    = . w k 7
    ^ 0
}
