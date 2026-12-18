// A struct's own field named `length` (AGORA-1187): `. p length` reads
// that field, a number, not a slice's length (`rhsUse` resolves the whole
// place first).

: P { i length i x }

@ main → i {
    : P p @ P { 3 4 }
    : i n . p length
    ( nurl_println_int + n . p x )
    ^ 0
}
