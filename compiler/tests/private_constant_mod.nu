// fixture: module; a strict module, where OPEN is every file's, HIDDEN its own.
pub : i OPEN 1
: i HIDDEN 5

pub @ hidden → i { ^ ?? 5 { HIDDEN → + HIDDEN 1 _ → 0 } }
