// string_view_moved_by_a_closure_that_then_clears_its_place: a closure moves the view `. q a` to `. q b` and gives `. q a` another value; the string is replaced, then `. x b` read (AGORA-1929).
// map: §2.10 | A2 | rejected | - | AGORA-1929: what a closure moves in its argument is read as it was before the body changed it
$ `stdlib/core/string.nu`

: S { s a s b }

@ mk s t → String { ^ ( string_from t ) }

@ main → i {
    : ~ String t ( mk `a text long enough for the heap` )
    : ~ S x @ S { ( string_data t ) `` }
    : ~ S y @ S { `` `` }
    : ( @ v inout S ) f \ inout S q → v { = . q b . q a = . q a `` }
    ( f x )
    = t ( mk `another text long enough for the heap` )
    ( nurl_println . x b )
    ^ 0
}
