// diag_supertrait_names.nu — behind the ':' of a trait's declaration stand
// traits. `% Show : Base P { … }`, meant to implement Show for the type P,
// was read as a trait that requires P: its methods became defaults that
// nothing called, and the program compiled without them.

: P { i x }

% Base [T] { @ base T t → i }

% Show : Base P { @ show P p → i { ^ . p x } }

@ main → i { ^ 0 }
