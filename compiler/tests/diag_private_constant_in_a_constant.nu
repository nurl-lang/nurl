// A module's private constant is private wherever its number would be read: in
// a constant's expression, as a constant's whole value, and as a pattern.
$ `compiler/tests/private_constant_mod.nu`

: i SUM + HIDDEN 1
: i SAME HIDDEN

@ first i n → i { ^ ?? n { HIDDEN → 0 _ → 1 } }

@ second i n → i { ^ ?? n { 1 | HIDDEN → 0 _ → 1 } }

@ main → i { ^ + ( first SUM ) ( second OPEN ) }
