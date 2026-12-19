// An instance of a generic that no file declares, under any import - a
// typo (AGORA-1367): refused where it is written, with no import to add.
: A { i x }
: B { ( Bax A ) a }

@ main → i {
    : B b @ B { @ ( Bax A ) { 0 } }
    ^ 0
}
