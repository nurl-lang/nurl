// fixture: module
// A slice type as a generic argument, in the third declaration on a line
// that begins inside a multi-line string, imported under an alias by
// diag_layout_error_in_an_aliased_module (AGORA-1417).
: Wrap [A] { A v }
: s greeting `first
second` : Pair { i n } : Two { Pair a Pair b } : Holder { ( Wrap [i ) field }
