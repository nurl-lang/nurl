// diag_cast_of_an_empty_struct.nu — a struct with no field has no number.

: Unit {}

@ number Unit u → i { ^ # i u }

@ main → i { ^ 0 }
