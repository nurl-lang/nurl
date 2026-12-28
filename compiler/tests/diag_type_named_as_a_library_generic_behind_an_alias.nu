// diag_type_named_as_a_library_generic_behind_an_alias.nu — a library module
// keeps its own names under an alias, so a type of the program's named as one
// of its generics is said to clash with it.

$ `stdlib/std/rc.nu` r

: Rc { i a }

@ main → i {
    : Rc c @ Rc { 4 }
    ^ . c a
}
