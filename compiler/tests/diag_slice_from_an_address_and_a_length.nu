// diag_slice_from_an_address_and_a_length.nu: outside `unsafe` a slice is not made from its parts (AGORA-1566).
@ longer [i v → [i { ^ @ [i { . v ptr 100000 } }

@ main → i {
    : [i v [i | 1 2]
    : [i w ( longer v )
    ^ . w 9
}
