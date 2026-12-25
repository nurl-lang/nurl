// slice_from_parts_in_a_literal_and_an_argument_is_refused: the same in a field, an option and an argument.
// map: §6.2 | A2 | rejected | - | AGORA-1566

: S { [i w i k }
@ take [i w → i { ^ . w 99999 }
@ main → i {
    : [i v [i | 1 2 3]
    : S x @ S { @ [i { . v ptr 100000 } 1 }
    ^ ( take . x w )
}
