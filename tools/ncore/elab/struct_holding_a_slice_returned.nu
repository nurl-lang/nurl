// A struct literal holding a slice of numbers, handed back at once
// (AGORA-1187): its slice literal's binding copied in on the return path
// too, the copy bound around the return (C.Elab's goLet, as letS binds
// it), the struct read by its slice's length in the caller.

: P { i k [i xs }

@ make i k → P {
    : [i s [i | 2 3 5]
    ^ @ P { k s }
}

@ main → i {
    : P p ( make 4 )
    : i n . . p xs length
    ( nurl_println_int + n . p k )
    ^ 0
}
