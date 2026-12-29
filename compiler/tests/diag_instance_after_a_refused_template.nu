// diag_instance_after_a_refused_template.nu — what follows an error in a
// template stands in the file too, at the template that holds the field, and
// not in a text made for its instance (AGORA-2054).
$ `stdlib/core/rcbox.nu`

: Impl [T] x T v }

: Held [T] { ( Shared ( Impl T ) ) c }

@ main → i {
    : ?( Held i ) h @ ?( Held i ) { F }
    ^ 0
}
