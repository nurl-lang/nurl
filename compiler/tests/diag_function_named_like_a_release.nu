// What releases a value of a type is `drop__` and the type: a function of the
// program with such a name was called in its place, or it was its own type's
// destructor by its name alone (AGORA-1552).
@ drop__Pair i a → i { ^ a }

@ main → i { ^ ( drop__Pair 1 ) }
