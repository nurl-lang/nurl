// diag_closure_from_its_parts.nu: outside `unsafe` a closure is not made from its parts (AGORA-1566).
@ main → i {
    : ( @ i i ) f \ i x → i { ^ + x 1 }
    : ( @ i i ) g @ ( @ i i ) { . f 0 . f 1 }
    ^ ( g 1 )
}
