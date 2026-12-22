// The compiler calls a `% Drop`'s `drop` itself, with the value that is
// being released: one parameter of the type, by value or `sink`, and no
// result. A second parameter was read out of a register no one set; it is
// refused, and the message gives the signature to write (AGORA-1442).
: D { i id }

% Drop D { @ drop D d i why → v { ( nurl_println_int + . d id why ) } }

@ main → i {
    : D a @ D { 1 }
    ^ 0
}
