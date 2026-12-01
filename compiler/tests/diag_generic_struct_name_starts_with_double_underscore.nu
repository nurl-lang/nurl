// A generic struct whose name starts with `__` is refused (AGORA-1084): an
// instance is spelled `Name__arg`, read up to the first `__`, so the
// instances of `__Guard` were not its own and `__Guard_drop` never ran —
// at scope exit or on a panic's unwind — without a word.
: __Guard [A] { A val i id }

@ __Guard_drop [A] sink ( __Guard A ) g → v { ( nurl_println `drop guard` ) }

@ main → i {
    : ( __Guard i ) g @ ( __Guard i ) { 5 1 }
    ^ 0
}
