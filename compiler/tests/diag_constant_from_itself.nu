// A constant that needs its own value has none, whichever is read first.
: i A + B 1

: i B * A 2

@ main → i { ^ A }
